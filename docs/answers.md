# What the hub answers, written down

The screens, `hubctl` and the online ordering site are built against the hub's calls and installed apart
from it. What a call **takes** has always been written down: a request model on the route, in
`/openapi.json`, and so in the call's line of `backend/tests/contract/routes.txt`. What a call **answers**
was not: every handler gives a plain dict, and the app's models were kept in step with it by hand. A field
renamed in the hub was found on a tablet. (Deep review of 2026-12-06, "The API contract: held by hand".)

So a call now says what it answers, one call after another.

## What there is

- **A type for each answer**, in `backend/src/pos/api/answers/`: a `TypedDict` for the answer and one for
  each thing inside it, a module for each part of the restaurant. A key that is not always there is
  `NotRequired`; one that may be `null` says `| None`. Money is `Money` (a string of dollars to the cent,
  `"8.50"`), a number passed on as it was typed is `Number` (`"6.25"`, `"0"`).
- **The route names it**: `@app.get("/orders/{order_id}/check", responses=gives(Check))`. For a status other
  than 200, `gives(Appended, 202)`.
- **It is in the hub's description of itself.** `/openapi.json` names the answer and writes out every type
  in it, so the call's line in `routes.txt` changes when its answer's shape does, as it already did for what
  the call takes.
- **Nothing is checked while the hub runs.** An answer is still built as a plain dict and written straight to
  JSON. Having FastAPI validate forty open checks took ten times as long as writing them
  (`pos.api.conditional.polled`), and a hub that answered 500 during service because a field was new would
  be worse than the field.
- **Every test holds it.** The tests' client reads each answer it is handed against what the route declares
  (`backend/tests/answers.py`, on for every test from `tests/conftest.py`). The answer may hold no key the
  declaration does not name, must hold every key it names, and each value must be of the declared kind: no
  number where a string is declared, no `null` where none is allowed, no amount that is not dollars to the
  cent. A test that gets an answer that does not fit fails at the line that asked, whatever the test is
  about, and says which key. The check alone is read more than a thousand times in a run of the suite.
- **Every call says what it answers.** A new call declares its answer, or
  `test_every_call_says_what_it_answers` fails (`backend/tests/contract/test_answers.py`). Six calls answer
  no JSON (the live stream, a photo, the menu's workbook, a recorded call, a picture a customer sent and
  the picture of a link): the test names them (`NO_JSON`) with what each answers, and holds that none of
  them declares. There was a list of the calls still to do, `undeclared.txt`, which only got shorter. On
  2026-12-08 it was empty and went.

Declared today, every answer the hub gives in JSON: what a screen reads while it takes an order, the
kitchen's while it makes it, the lists of what is still to come, the day and its dishes as a manager reads
them, everything else a screen is answered from an order, every setting of the location, what the hub
says of itself, its keys, its screens and its people, the front of the house, and the papers, the orders
from the website, the addresses and the photos:

- the check (`GET /orders/{order_id}/check`);
- the answer to appended operations (`POST /orders/{order_id}/ops`);
- the order as its log replays it (`GET /orders/{order_id}`, the order in `GET /orders/last`, and each order
  of `GET /orders`, whole or `brief`);
- the floor with the open checks on each table (`GET /floor`);
- the menus open now (`GET /menu`) and a dish with the choices it asks for (`GET /menu/items/{item_id}`);
- what a station's screen has to make (`GET /kitchen/screen`) and the pass (`GET /kitchen/pass`). The two
  answer nearly the same and are declared apart, so that neither drifts into the other: the pass says that
  it is one (`pass`), and each of its dishes says where it is cooked (`cooks`); a station's screen says
  neither;
- the orders still to come by the day each is for (`GET /orders/ahead`), and what a day of them needs
  made, station by station (`GET /orders/ahead/prep`);
- the day's report (`GET /reports/day`) and the day so far beside the same weekday a week ago
  (`GET /reports/today`), which holds that report as its `day`. The two days are declared apart for one
  key: the time clock's part of the day so far also says the net sales for each hour worked;
- the sales of a span of days beside the days before (`GET /reports/sales`), and the same days as a table
  for a spreadsheet (`GET /reports/sales/sheet`). A span splits its sales into the rows the day's report
  has, so those are declared once; the day so far holds a span as its `before`;
- the dishes sold in a span of days beside the days before (`GET /reports/dishes`), and the food cost week
  after week (`GET /reports/dishes/weeks`), each week of which is that report for its seven days. What a
  row may say of its cost, of the days before and of the food cost it is held to is declared once and
  shared by a dish, a size and a category. The week's food cost the day so far holds (`food_cost`) is
  Dishes sold's own figure and is declared here with it;
- what came off the register and why (`GET /reports/adjustments`): the discounts and charges as their
  checks say them, and the voids, the dishes taken off and the dishes sold at a typed price, each row with
  the check it is on;
- how long the kitchen took (`GET /reports/kitchen`), the suggestions taken (`GET /reports/suggestions`)
  and the waste of a span of days (`GET /reports/waste`);
- a check's history (`GET /orders/{order_id}/history`). A step is one of 29 shapes, told apart by its
  `what`, and each is declared with its own keys, so a step of a new kind fails the tests until it is
  written down. What a step passes on of the log (what a field was and is now) is declared as anything:
  the history shows what was written;
- the guests (`pos.api.answers.guests`): the list (`GET /reports/guests`), one guest read closely and
  what is kept of them (`GET` and `PUT /reports/guests/{phone}`), points given or taken by hand
  (`GET /reports/guests/points`, `POST /reports/guests/{phone}/points`), the tags on offer
  (`GET /reports/guests/tags`), who paid a check (`GET /reports/guests/payers`, and `GET` and `POST` of one
  check there, `POST /orders/{order_id}/payer`), and for one check the parties seated on it, its tags and
  what its points can be spent on (`GET /orders/{order_id}/seated`, `/tags`, `/points`). A guest's row is
  declared once and is the same in the list, read closely and on a check;
- a customer's card for a number (`GET /customers/lookup`), the numbers a few digits match
  (`POST /customers/match`), the note kept of one (`PUT /customers/{phone}`), the tags a card may show
  (`GET /customers/tags`), the same order again (`GET /orders/{order_id}/again`) and the calls recorded
  for an order (`GET /orders/{order_id}/calls`);
- the drivers' runs (`GET /deliveries/runs`), and the deliveries at Shipday with what came of each thing
  asked of it (`GET /shipday`, `POST /shipday/ask`, `/shipday/send` and the four of one order). Every one
  of those answers with Shipday's picture after it, which is declared once;
- the guest's display (`GET /guest-display`, with `POST /guest-display/showing`, `/guest-display/tip` and
  `GET /guest-display/displays`). Its amounts are written for a guest to read, with a comma in the
  thousands, and are declared as words, not as `Money`;
- the staff's contests (`GET /contests`, `GET /reports/contests/{contest_id}`), and whose turn it is on
  the floor (`POST /floor/turn`);
- every setting of the location, all there is under `/settings/`. A setting answers the same to whoever
  reads it and to the manager who just saved it, so each is declared once, as what is kept (`BagKept`,
  `PrintersKept`), and its `GET` and its `PUT` name the same answer. The ones that belong to no one part
  are in `pos.api.answers.settings`; the others are with their part (`printing`, `layouts`, `delivery`,
  `points`, `contests`, `shipday`, `display`, `floor`, `kitchen`, `waste`). Several say more than is kept:
  what this hub can do (whether it has a map service, a printer to print bills at), and what a save is
  held to;
- the layouts of the papers (`GET` and `PUT /settings/print_layouts`). A layout is a list of elements, and
  an element is one of nine kinds told apart by its `kind`, each declared with its own keys. A row of
  columns and a box hold elements themselves, one inside the other at most, so the two are declared four
  times: as they stand in a layout, and as each stands inside the other, where it holds a shorter list;
- the page Keys and connections (`pos.api.answers.keys`): every call under `/hub/keys`, `/hub/online`,
  `/hub/texts` and `/hub/shipday` answers the whole page again, declared once (`HubKeysNow`), and adding
  an account or trying something answers the page with one key more, declared as the page and that key
  (`WayInTried`, `TextTried`). Two tries say what came of them under the same key, `tried`: the way in's
  says how each knock fared, the texts' what became of the one text;
- the people (`pos.api.answers.staff`): a sign-in by PIN or tag and by face (`POST /signin`,
  `/signin/face`), a manager's PIN on the spot (`POST /approvals`) and for the back office
  (`POST /admin/session`), the staff as the screens name them (`GET /staff`), what a person set for
  themselves (`/staff/{staff_id}/preferences`), the faces and tags a manager enrolls (`/faces/status`,
  `/admin/staff` and the four under it), and the staff list a manager keeps (`/hub/staff`);
- the screens of the location (`pos.api.answers.screens`: `/screens` and the six under it, `GET /devices`),
  the push relay (`pos.api.answers.push`, the four under `/push`), and what the hub says of itself
  (`pos.api.answers.system`: `GET /health`, `/messages` and `/ops`). `GET /ops` answers the log as it was
  written, so what an operation carries is declared as anything there;
- the menu editor's calls (`pos.api.answers.menu_editor`): the whole menu by kind (`GET /admin/menu`), a
  type for each of the sixteen kinds of definition as `pos.menu.defs` keeps it, what a save and a
  spreadsheet came to, the audit log, and the prices that saves changed (`PriceChanges`, and what printing
  one save answers). A number of the menu is words in plain digits (`Number`). A row
  of the audit log is declared by its own keys, and the changed row before and after as anything: it is
  the database's row of whichever table changed;
- the host's two lists (`pos.api.answers.host`): a day's book and tonight's waitlist, each declared once
  and again as what a change answers, which is the same with the reservation or the party that changed
  (`BookingChanged`, `PartyChanged`); the tables a caller booked, and the wait to suggest. The bonus that
  is due a party's number is there only where the screen asked for it, so it is declared as not always
  there;
- the shift notes and the manager's log (`pos.api.answers.notes`). A note is declared as it is written,
  and once more for each place it is shown: to one person, up on the manager's board, and come down;
- the texts with customers (`pos.api.answers.texts`): the conversations, one of them, a text sent, and
  what a file or a link in a text is. A file is one of eight things and a link one of four, told apart
  by `is`; each is declared as one type whose other keys are not always there, since a call names one
  answer;
- the desk phones (`pos.api.answers.phones`): the calls picked up, where a call stands, the PBX's
  extensions, and how the hub stands with the PBX and with its recordings. A hub that was told of no PBX
  leaves the link's own keys out;
- what hangs under `/menu` beside the tiles (`pos.api.answers.menu`): the revision, the allergens, every
  dish in one read, the search and the 86 board. `POST /menu/price` answers a dish as a line of a check
  carries it, which was declared with the order (`Priced`);
- the time clock (`pos.api.answers.timeclock`): where the person at the clock stands, a shift as a
  manager corrects it, and the hours of a stretch of time, where each shift comes with its log;
- a day of the waste log and an entry of it (`pos.api.answers.waste`), beside the report;
- the printers and their jobs (`pos.api.answers.prints`): how each printer stands (`GET /print/printers`),
  which stations print where (`GET /print/stations`), the printers found on the network and one asked
  what it is (`POST /print/discover`, `/print/identify`), the jobs waiting with what is held back
  (`GET /print/jobs`), and a job claimed, done or failed by the screen that carries it to its printer. A
  job is declared once, as it stands now (`PrintJobNow`); the job a relay claims also holds its bytes;
- what a call answers that puts something on paper. Each answers 202 with the job it queued and says
  more of its own: a bill how many jobs and bills (`POST /orders/{order_id}/bill`), a sample and a
  layout's sample the printer that took it (`POST /print/bill-sample`, `/print/layouts/sample`), the
  demo tickets how many (`POST /print/test`). The day's report, the prep list, a pack sheet and the bag
  labels answer the job's id and the printer alone, and are declared apart from a job;
- a paper as the hub wrote it down, step by step (`PaperStep`), in a layout's preview
  (`POST /print/layouts/preview`) and in the print log. A step is one of twelve kinds told apart by its
  `k`: the page's width, a line, two columns, a rule, a feed, a cut, a beep, a drawer pulse, a 2D barcode,
  a bitmap, a grid and a box. A grid and a box hold steps themselves, as a layout's row and box hold
  elements, and are declared the same way: as each stands on a page, and as each stands inside the other,
  where it holds neither;
- the print log (`GET /print/log`, `/print/log/paper`, `POST /print/log/reprint`). A print is declared
  once as the log has it (`PrintLogged`), and again for each call that says more: in the list a search
  says on which line of the paper it found the words, and a print read alone comes with its pages;
- the orders from the website (`pos.api.answers.online`): what the screens are told of them
  (`GET /online/status`, `POST /online/seen`), what asking the service now came to
  (`POST /online/fetch`), an order as the hub kept it (`GET /online/orders/{ext_id}`) and what the
  service's own push is answered (`POST /online/push`). The kept order holds the order as the service
  sent it, which is declared as anything: it is the service's own;
- an address as it is typed and one in its parts (`POST /addresses/suggest`, `/addresses/whole`), how far
  a delivery goes and what the map services were asked today (`POST /delivery/distance`,
  `GET /maps/status`; `pos.api.answers.delivery`), and the discounts and charges a check may be given
  (`GET /pricing/rules`);
- a picture a screen took and the list of those kept (`POST` and `GET /events/photos`).

With these, every answer the app's own tests are written against (`apps/pos_app/test/fixtures/`) is a
declared one.

Not everything in an answer is the hub's own. An order's `fields` and a dish's `request` are what a screen
wrote, and the hub passes them on: it checks who may write and what a dish costs, not the kind of every
value. Both are declared all the same, as the hub's own writers and this repository's app write them:
`fields` field by field (`OrderFields`, held to `ORDER_FIELDS` by a test), and `request` as the menu reads it
(`DishRequest`), because the app opens a dish's choices again from it and counts on its shape. Since the
door a screen can write no value of another kind, and what a log from before it holds of one is left out as
the order is answered ([A log from before the door](operations.md#a-log-from-before-the-door)).

## Declaring a call's answer

1. Write the answer's type in the module of its part under `pos/api/answers/` (a new part gets a module).
   Names are the hub's own across all parts, since `/openapi.json` keeps them in one list: `CheckLine`, not
   `Line`. Two types of one name are told apart there by where each is written, which renames the first
   in every call that says it; `test_no_two_declared_types_go_by_one_name` fails for both.
2. Put `responses=gives(TheAnswer)` on the route.
3. Run the tests of that part. Where the hub answers something the type does not allow, the test that got
   it says so: a key that is only sometimes there, a `null`, an amount written another way. Say it in the
   type as the hub really answers it; changing what the hub answers is another piece of work, and the app
   has to follow it.
4. Give the call an example in `tests/contract/test_answers.py` (`EXAMPLES`): one request with as much in
   its answer as a busy table has, so the declaration is read even if every other test of it goes.
5. `POS_ROUTES_WRITE=1 pytest tests/contract` writes the call's new line in `routes.txt` and the app's
   file of declared answers. Read the difference.
6. Give the call its line in the app's test (`reads`, and `own` for the lists the answer is about; "The app's
   side" below).

## Changing an answer

Add a key, and the first test that reads it fails until the type names it; then `routes.txt` changes a line.
That line is the reminder: the app reads this answer too (a check in `apps/pos_app/lib/menu.dart`), and the
app is installed apart from the hub. A new key an older app ignores is safe. A key renamed, removed or changed
in kind is not, and needs the app's side in the same change or a hub that still gives the old key for a
while.

## The app's side

The app's models are written by hand, and a test holds them to the declarations.

- **`apps/pos_app/test/answers.json`** is the declared answers as the hub's description writes them out: for
  each declaring call the name of its answer, and every type such an answer is made of. The hub's tests write
  it (`POS_ROUTES_WRITE=1 pytest tests/contract`) and fail when it is out of date. So a declared answer that
  changes changes a file in the app, and the app's tests run.
- **`apps/pos_app/test/answers_test.dart`** makes up an answer from each declaration and hands it to the
  model that reads it (`Check.fromJson`, `Order.fromJson`, `FloorPlan.fromJson`, `Menu.fromJson`,
  `ItemDetail.fromJson`, `AppendResult.fromJson`, `KitchenBoard.fromJson`, `OrdersAhead.fromJson`,
  `PrepList.fromJson`, `DayReport.fromJson`, `TodayReport.fromJson`, `SalesReport.fromJson`,
  `SalesSheet.fromJson`, `DishesReport.fromJson`, `FoodCostWeeks.fromJson`, `AdjustmentsReport.fromJson`,
  `KitchenTimes.fromJson`, `SuggestionsReport.fromJson`, `WasteReport.fromJson`, `CheckHistory.fromJson`,
  `GuestsReport.fromJson`, `GuestDetail.fromJson`, `CustomerCard.fromJson`, `RunsReport.fromJson`,
  `ShipdayBoard.fromJson` and the rest: the test's `readers` is the whole list), twice. Once whole, every
  key there and nothing null: the model must read it, and must ask for no key the declaration does not
  name, at any depth. Once bare, only the keys the hub always sends and null wherever null is allowed: the
  model must read that too. A list whose things are one of several shapes (the steps of a history) is
  made with one of each, and the history is then put into words as the screen does it, since that is
  where a step's keys are read.

- **The lists an answer is about** stand in that test too (`own`), and its model throws where one of them is
  gone or is something else: the page then says that it could not be read, and not that there is nothing
  ([An answer this app does not know](hub-reliability.md#an-answer-this-app-does-not-know)). An answer whose
  lists may be missing says why in `readWithout`; a new answer with a list that the hub always sends stands in
  one of the two, or the test fails.

What this catches, before a tablet does:

- the hub renames or drops a key the app reads: the app asks for a key the declaration no longer names;
- the hub changes the kind of a value: the made-up answer has the new kind, and the model's cast fails;
- the hub makes a key optional or lets it be null, and the app counted on it: the bare answer fails.

A key the app asks for on purpose where the declaration names none is listed in the test (`unnamed`) with
why. Each one today is a model that reads two answers, one of which says more than the other:
`Order.fromJson` reads a whole order and one of the brief list; `KitchenBoard.fromJson` reads a station's
screen and the pass; `SeatedParty.fromJson` reads a party as the floor names it (a name and its tags) and
as one check's own list says all of it; `TaxLine.fromJson` reads a rate of the check's tax table and a line
of its tax, which also says what it came to. The day's report has three such models: `DayRow.fromJson`
reads a row of every split of the sales and of the money taken, a day's or a span's, and each split says
only its own (a menu has no hour, an hour no name); `DayCheck.fromJson` reads a check of every list, and
only the checks left from an earlier day say which day; `DayClock.fromJson` reads the time clock's part of
the day's report and of the day so far, and only the second says the net sales for each hour worked. And
`TaxExempts.fromJson` reads the checks charged no tax of a day and of a span: the day's report lists
them, and a span only adds them up. Dishes sold has two: `SoldRow.fromJson` reads a size of a dish, a name
typed for one, a choice made on one and the rest of a category, and each says only its own (only a choice
has a group, a typed name has no days before and no cost); `DishesReport.fromJson` reads Dishes sold and
a week of the food cost, and only the first says the most days it reads and its clock. The kitchen's times
have two as well: `TookRow.fromJson` reads a station, an hour, a day and a dish, and
`KitchenTimesSpan.fromJson` reads the days asked for and the days before, which say only their totals.
`ReportTotal.fromJson` reads every total of the adjustments, and only those of the voids, the dishes taken
off and the typed ones say how many rows they add up. `WasteRow.fromJson` reads a day, a reason and a dish
of the waste, and only a dish says whether it was typed. `Contest.fromJson` reads a contest on a person's
own screen and one with its whole board: only the first says where they stand, only the second what the
board comes to. `PointsRules.fromJson` reads the rules as the guests' list shows them and the setting,
which also says what a save is held to. `HandChange.fromJson` reads every change made by hand and one
guest's own, which also say the last day the points count. `ShipdayOrder.fromJson` reads a delivery on
its way and one that ended, `ShipdayChanged.fromJson` every change asked of Shipday and the one that may
mark the check Ready, and `RewardLine.of` a dish that can be traded for points and one already had.

The settings added five. `Contest.fromJson` reads a contest of the manager's list too, which says only
what is kept of it. `FloorPlanEdit.fromJson` hands the editor's plan to the model of the floor, which also
reads the checks on it. `GuestDisplayRules.fromJson` reads the location's rules and one display's own, and
only the first names displays. `RestaurantDetails.fromJson` reads the details as they are kept and as a
layout's sample shows them. And `LayoutElement.fromJson` reads an element wherever it stands, asking each
for what a row and a box say, where the hub keeps no row in a row and no box in a box.

The hub's own pages added three. `HubKeys.fromJson` reads the page Keys and connections as each of its
calls answers it, and asks every answer for what only some say: which account was added, and what each
try came to. `EnrolledScreen.fromJson` reads a screen of the list, which says whether it is the one
asking, and the screen whose key was just taken back. `StaffList.fromJson` reads the staff after every
change, and only adding somebody says who was added. A sign-in has no model of its own: the session takes
the answer (`Session.applySignIn`), so the test hands the made-up sign-in to a session, for a PIN and for
the one a frame off the camera carries.

The front of the house added five. `Book.fromJson` and `Waitlist.fromJson` read the book and the list as
they are read and as a change answers them, and only a change says what it was made to. `Booking.fromJson`
reads a reservation of the book and a table a caller booked, which says neither what it clashes with nor
what bonus is due. `ShiftNote.fromJson` reads a note in each of the four places the hub answers one.
`ClockShift.fromJson` reads a shift with its log, as the hours list it, and without, as every other answer
has it.

The papers added two. `PaperStep.fromJson` reads a step of a paper wherever it stands, and asks every one
for what the page's width, a grid and a box say, where the hub says the width only on the page itself and
puts no grid in a grid and no box in a box. `PrintEntry.fromJson` reads a print of the log's list, where a
search says on which line of the paper it found the words, and a print with its paper or printed again,
which searched for nothing.

Until the kitchen's screens were declared the test lost track of a model that reads a thing inside an
answer through `cast` (a ticket's dishes, the floor's parties, the tax table's rates): the keys asked for
in there were not looked at. It follows a model through that now. What it then found is in the list
above: the last two cases, and a station's dishes being asked where they are cooked. None was a key the
hub had renamed or dropped.

A call that newly declares its answer gets a line in the test's `reads` (which of the app's models read
it), or the test fails; a call the app never makes says so there with an empty list, and so does one whose
answer the app reads where it asks, with no model (the tags of a check, whose turn it is, a setting that
is one switch), or of which it reads only whether the hub took it (a tip tapped on the guest's display).

## What this does not do yet

- The answers of refusals (a 404's or a 409's body) are not declared; only the answer when all is well.
- The app's test makes up one whole answer and one bare one. Where a single value is one of several
  shapes (a dish's `priced`), it makes the first; only a list gets one of each.
- An answer the app reads where it asks, with no model, is held by nothing on the app's side: 36 of the
  calls in `reads` today. Six are the three settings that are one switch (seats, PIN entry, faces),
  13 came with the hub's own pages: a manager's approval and back-office session, the screens heard
  from, a screen's enrollment, a rule turned on, what a push came to, a tag or a face forgotten, a save
  of the menu and its audit log; two with the front of the house: the menu's revision, and the hub's
  link to the PBX; and ten with the papers: the eight calls that print, of which the app reads the printer
  that took the paper or how many were queued, the printers by name and address, and the job a screen
  claims to carry to its printer.
- The app never asks 13 of the declared calls: a person asks at the hub's own terminal or from a browser,
  the website's service does, or the app has the same from another call. Of 11 it reads only whether the
  hub took what was sent. The hub's tests hold those answers; nothing on the app's side has to.
- An order from the website is kept as the service sent it, and `GET /online/orders/{ext_id}` passes that
  on under `order`, declared as anything.
- A setting is declared as the hub keeps it today. One kept by an older hub is answered as it was kept
  then, over today's defaults one level deep (`pos.settings._merged`), and the layouts as their fields
  are named today (`upgraded_layouts`). No test stores a setting as an older hub left it against these
  declarations, except where a part's own tests do (the map services in `test_drive_lookups.py`, a printer
  saved before it could print its stations apart in `test_separate_tickets.py`).
- A made-up string is `"x"`, or `"1.00"` where money is declared. A model that reads a string as something
  else and stops where it cannot gets one it can read, named in the test (`words`). There is one today: the
  first and last day of the week's food cost the day so far holds, which `WeekFoodCost.of` reads as dates
  and reads nothing more of without them.
