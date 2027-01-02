# What the POS does, feature by feature

A paragraph on each part of the POS, with the document that says the rest. This is the catalogue the
repository's README carried until 2026-12-06; the README is now the short index (every document by area), and
this page is where a feature is described in a breath. Paths are from the top of the repository.

- Architecture (draft 8): `docs/architecture.html` (also published at https://claude.ai/artifact/NyhuxEexcTSdNhYkJ6n4ay)
- Menu engine specification: `docs/menu-engine-design.md` (the binding spec for the engine)
- Decisions: `docs/adr/`
- Offline runbook (the cards the app shows from its status icon, to print for every station): `docs/offline-runbook.md`
- When something breaks in the app (a start that fails says which step failed and can be tried again; a
  part of a screen that cannot be drawn says so in words; what went wrong is kept under Settings; a
  mistyped hub address is refused; an answer the app cannot read fails like any other call; the list of
  checks, the floor map, the menu and a dish say when they could not be read, with Try again):
  `docs/when-something-breaks.md`
- Taps do not wait (a dish shows before the disk has it; a hub's answer shows before it is saved; To go, Pay
  and Discount open from what the screen holds; the checks and the floor are there in the first frame of a
  sign-in; signing in redraws nothing; the guest list is read by a worker; pictures in tiles are decoded
  for the tile): `docs/taps-do-not-wait.md`
- Menus (Food, Drinks and Lunch as tabs on the order screen, what is on which, where a drink prints, moving a
  running hub's drinks to their menu; since 27 December 2026 the days and hours of each menu are typed in the
  menu editor, and so is the price a dish has on one menu alone, such as its lunch price): `docs/menus.md`
- Choices that are dishes (the soup with a lunch special, the rolls of a maki combination; a group that offers a
  whole category; a chosen dish's own choices asked under it; the check and the tickets): `docs/modifiers.md`
- What Extra, On the side and Light cost (Extra charges a paid option twice, a free one stays free; the
  location's rule and a group that charges otherwise, both in the menu editor): `docs/word-prices.md`
- Discounts, comps and service charges (reasons, who approves, a comp for several dishes picked up together,
  the rules file, the report): `docs/discounts.md`
- What a screen works out by itself before the hub answers (the total of a check, tax by class of dish, a
  choice's price, discount stacking), the one exact way the app reads money, and the worked examples that
  hold the app and the hub to the same arithmetic: `docs/offline-totals.md`
- Rounding to the cent (the location's rule for an amount that falls between two cents: seven rules, each
  with worked examples and a box to try an amount of your own; which amounts go by it; a check keeps the
  rule it was opened under): `docs/rounding.md`
- Voids of sent dishes (a reason, a manager's PIN unless the location lets servers void, several dishes
  voided together with one reason and one PIN, the report of who voided what and why, and of every dish
  taken off a check before it was sent): `docs/voids.md`
- Closing a check asks how it was paid (cash with the change, or paid elsewhere, a part of it or the whole),
  and one nobody paid closes only with a reason and a manager's PIN; the hub keeps a check open where it
  knows of a dish the closing screen had not seen: `docs/voids.md`, "Closing a check with money owed"
- Allergies told at the table (the Allergy chip for a seat or the whole table, the block on every station's
  ticket, the notice when one is told after dishes were sent, what the mark on the check does and does not
  know): `docs/allergies.md`
- Sold out, and a number left (86 a dish, or type how many are left: the tile counts down as it sells, the
  dish sells out at zero, the number clears overnight; the manager's list of what is out and running low):
  `docs/eighty-six.md`
- Counter mode and takeout (order numbers, pay first, future orders, quote times with the kitchen rush and
  big orders, ready texts): `docs/counter-mode.md`
- Delivery orders (Pickup or Delivery on the to-go form, the address and a note for the driver, the
  address of a customer's last delivery already filled in, Delivery's own quote, DELIVERY on every ticket
  and where it goes on the bill, Delivered in place of Picked up; an order handed to a driver is Out, the
  customer is told it is on its way, and the Deliveries screen says what waits and what each driver has
  out; Runs says what each driver took out over the day, run by run; a delivery fee by how far it goes or
  how long the drive is, picked on the order from the location's own prices, off until they are set; with a
  map service's key on the hub, the distance is looked up from the address and its price picked, and a
  customer who orders again to the same address is not looked up a second time; Google Maps can be a
  second map service, asked when the first gives no distance, whose figures pick the price and are not
  kept; with live traffic turned on, a delivery for now is promised the kitchen's minutes and the drive as
  the roads are at that minute, and the fee never goes by it; Mapbox and Azure Maps can be asked both
  things as well, a manager drags the services into the order they are asked and turns each on or off, and
  a small badge on the form says who answered and how many of its day's lookups are left; while an address
  is typed, a list under the
  box says what it could become, the restaurant's own earlier deliveries first and, where a manager turned
  it on, Google's answers after them): `docs/delivery.md`
- Finding a check (a search box on the list of checks: name, phone, table, order number or server, open
  and closed; another day's checks for a manager; the check of a table whose party the host seated from
  the book or the waitlist says the party's name in the list and is found by it): `docs/finding-checks.md`
- Checks nobody closed (the lists keep to the open checks of the last three days and say how many are older;
  Older checks lists those by day, with what is owed, and a manager closes them in one go with one PIN: no
  sale is voided, and what nobody paid stays in the report of its day): `docs/left-open.md`
- Customers remembered by their phone number (who is calling on the to-go form, how often they ordered, one
  note line, the tags a manager put on them, their past orders with Same again at today's menu):
  `docs/customers.md`
- The customers from before this POS (a sheet of them, one a phone number, loaded at the hub's terminal with
  `hubctl customers import`: a number this POS never took an order from has its name, its addresses, its
  note and how often it ordered before, and is a guest of the guest list; a payment card number in the
  sheet is never kept):
  `docs/customer-list.md`
- Location settings (coursing on or off, the courses by name, guests and seats on or off, quote times; manager
  only) and arranging the check by dragging its lines: `docs/location-settings.md`
- Courses for tables only (a to-go order and a bar tab offer no course, list their dishes under one heading
  and fire everything; no ticket or kitchen screen of theirs says a course; the hub keeps the rule for
  every screen): `docs/location-settings.md`, "Only a table's check is coursed"
- Seats for tables only (a to-go order and a bar tab offer no seat and no dish of theirs says one, a tab is
  not split by seat and its ticket marks none; a to-go order keeps its bags): `docs/location-settings.md`,
  "Only a table's check has seats"
- The floor map at a glance (every table where the plan has it and as large as the aisles allow, words at
  a size that reads on a phone as on a Mac, a small table saying less and its room saying the rest, the
  marks no table loses): `docs/floor-map.md`
- The floor editor (Location › Floor plan: a manager moves, sizes and turns the tables on the plan, adds
  ready-made ones, lines several up, and adds, names and takes off rooms; nothing takes effect before Save,
  and a table in use keeps its name and its place on the plan): `docs/floor-editor.md`
- Whose table it is (the server's name on each busy table, a server taking a table by opening it, the host
  giving a table to a server and handing one over, the `host` role, whose turn the next table is, and
  **Mine**, which fades the other servers' tables on the floor map): `docs/table-servers.md`
- Printers and stations (where a dish prints, the printers with their fallbacks set from the app, finding them on
  the network, to-go orders at the takeout counter with PAID or NOT PAID on the bag's ticket, tickets that say
  "Ticket 2 of 3" and name the other stations cooking): `docs/printing.md`
- The guest's bill (the Bill button beside the total, what the paper says, which printer it comes out of, a
  screen's own printer, the restaurant's lines at the top and the foot): `docs/bill.md`; the restaurant's
  own details (name, address, phone, fax, email, website, hours), typed once and printed piece by piece:
  `docs/restaurant-details.md`
- How big a line of a ticket or a bill prints (ten sizes on a slider in Ticket and bill layouts, and Tall and
  Wide, which stretch any of them; what an Epson and a Star do with each): `docs/print-sizes.md`
- A dish's two names for its kitchen ticket (a box for the English one and a box for the Chinese one in the
  menu editor; a ticket or a pack sheet prints both, English alone or Chinese alone, by two switches of its
  layout's Dishes, and both side by side or above and below, either language first; the menu that was there
  is read as the two): `docs/kitchen-names.md`
- Splitting a check (by seat in one tap, dishes moved or shared between checks, evenly; what each check
  comes to and its bill; one order all along): `docs/split.md`
- Moving a table, merging two checks, moving dishes to another table's check and giving all of a server's
  tables to another (nothing voided, nothing rung in twice, a MOVED slip for the kitchen): `docs/moves.md`
- Moving a dish, or all of a seat's dishes, to another seat of the table (a dish dragged onto Seat at the
  foot of the check; nothing voided, and a cook is told only when it lands on a seat with an allergy):
  `docs/moves.md`, "Moving dishes to another seat"
- Holding a dish back (a dish dragged onto Hold at the foot of the check is left by the next fire, even the
  fire of its own course; once that fire sent other dishes the hold is over; the mark on the dish takes no
  room): `docs/hold.md`
- The same round again (the last line of the Fire button's menu: the drinks a table or a tab had last come up
  already picked, one tap more or fewer of any, and go on the check and to the bar at once, each for its seat
  with its choices and note; earlier rounds are under it, and what is sold out is left out):
  `docs/round-again.md`
- Bar tabs (a check with a name and no table, opened with the Tab button; found again under Tabs or by its
  name; on no floor map; given a table when the party sits down, onto that table's check or beside it):
  `docs/bar-tabs.md`
- Orders that open with nothing asked (To go, a free table and Tab go straight to the order; the name, the
  number, an email address and the rest are boxes on the order, one slim line on a phone; a name is never
  needed; what a delivery or a later order cannot do without is asked when it is sent):
  `docs/order-details.md`
- The waitlist (the parties waiting for a table in the order they came: name, guests, the wait they were
  told, a phone number and a note; the wait turns amber, then red; the wait to tell the next party is
  suggested from how tonight's parties waited; one tap texts a party that its table is ready, with a few
  seconds to take it back, and what the guest answers stands beside the name; Seat brings up the floor map
  and the table tapped is theirs; tonight's list only, and no names kept after it): `docs/waitlist.md`
- Reservations (the book of tables booked for today and the days ahead: name, guests, day and time, a
  table to hold, a phone number and a note; a time turns amber, then red; Seat brings up the floor map and
  the table tapped is theirs; cancelled and no-show, with a way back; a table booked for today says so on
  the floor map, and asks before somebody else is sat there; a table is booked from the form a call
  opens, and a caller's own reservations are on it; the waitlist's button counts the booked tables still
  to come; no deposit, and nothing sent to the guest):
  `docs/reservations.md`
- Who may do what (a table under Location where a manager or an owner hands any of fourteen powers to the
  servers, bartenders, hosts, cashiers or the kitchen, or takes them back: approving a void or a comp, the
  reports, the guest list, the hours, the menu; it starts as the rules always were, and a manager and an
  owner always may do everything): `docs/roles.md`
- Keys and connections (a manager types the hub's keys for the map service, Google Maps, GloriaFood and
  Apple's push in the app, under Location, where they used to be put on the hub in its terminal; a typed
  key is sealed on the hub, in use at once, and never shown again): `docs/hub-keys.md`
- Screens (each iPad and Mac is enrolled once by a manager, on the screen itself, and sends a key of its own
  with every call; a lost screen's key is taken back under Location, Screens, and once every screen is
  enrolled the hub turns away any without a key): `docs/screens.md`
- Shipday (the hub reads the restaurant's deliveries and drivers in Shipday with its own key, and the
  Deliveries screen shows them together with the POS's own deliveries, every delivery once, by how far
  along it is, a check that is a delivery in Shipday as one card, with when it is expected where Shipday
  says; from that screen a delivery is given to a driver, taken back, marked as it goes
  (started, picked up, delivered, failed) or said to be ready for pickup, each by a tap that says so, and
  nothing else is changed in Shipday; a delivery whose check is marked Ready on the POS is told to Shipday
  as ready for pickup by the hub itself, once; the other way, a delivery picked up in Shipday takes its
  check Out and one delivered there closes it by itself, with no second text and a check with money due
  left open; a manager turns either off under Location; and a delivery taken at the POS, on the phone or at
  the counter, is made a delivery in Shipday by a tap on Send to Shipday, which asks first, never by itself
  and never twice; Delivered on a check that is a delivery in Shipday closes the check and ends the delivery
  there, for a bag somebody brought without Shipday's app): `docs/shipday.md`
- Tax-exempt checks (a manager marks a check exempt from sales tax with their PIN; the organisation and its
  certificate number stay with the check, print on the bill and are listed in the day's report; every sale
  stays in the sales): `docs/tax-exempt.md`
- When a dish was sent (the check says when the kitchen got each course and how long ago; a dish that went
  later says its own time): `docs/time-sent.md`
- Locking an idle screen (minutes per device, off to start; the sign-in pad comes over what was open and
  nothing is closed): `docs/idle-lock.md`
- Keeping the screen on, and brightness that follows the room (a switch per device keeps the screen from
  dimming or turning off by itself; the brightness is left to the device's own automatic brightness, which
  the app switches on for Android and which an iPhone, iPad or Mac switch in their own settings):
  `docs/screen-light.md`
- Auto-confirm PINs (a PIN is taken on its fourth digit wherever one is asked for, as an iPhone takes a
  passcode: the sign-in pad, the time clock, a manager's approval, the back office; a switch under
  Location, on to start; off, a PIN waits for OK; a wrong PIN empties what was typed for the next try):
  `docs/location-settings.md`, "Auto-confirm PINs"
- Back to sign-in after sending (a switch per device, for a screen several people share: leaving a check
  after a send signs out): `docs/sign-in-after-sending.md`
- The screen a device opens on (the floor map or the list of checks, picked per device: the host stand on the
  tables, the counter on the to-go orders): `docs/opening-screen.md`
- Screens that skip a station (a manager says which stations a screen prints no ticket at: drinks rung at the
  bar's own screen print nothing at the bar): `docs/ticket-skips.md`
- Off-menu dishes and market prices (Open Food and its like ask what the dish is and its price when rung; any
  dish can be set to ask its price; a report lists every typed price): `docs/off-menu-dish.md`
- A dish that goes to its own course (the menu says which course a category's dishes are served in, and a
  dish may say its own; a table's check then opens on **Auto** and each dish rung in lands in its course with
  nobody picking one; a course tapped still takes every next dish; set in the menu editor, nothing changes
  until it is): `docs/own-course.md`
- What goes with a dish (a manager says on each dish which dishes go with it; once it is rung the order
  screen shows them under the menu, one tap each; nothing is added that nobody tapped; a report says how
  many were added, with which dish and by whom): `docs/goes-with.md`
- The time clock (off to start; staff clock in and out and take breaks with their PIN at any screen; a
  shift nobody ended is closed at 4 AM and marked; a manager reads the hours and corrects a shift with a
  reason the log keeps): `docs/time-clock.md`
- Today (the owner's phone view: net sales so far and whether tonight is ahead of or behind the same day last
  week at this time, the open checks, what came off, who is on the clock, 86 a dish and the kitchen rush from
  the phone, the night hour by hour, and where a food cost is aimed for, the food cost of the seven days
  before with the categories over their number, each better or worse than the seven days before those; it
  reads again by itself): `docs/today.md`
- The day's report (what is still open, the sales, the money taken by how it was paid, the sales by category,
  kind of order, person and hour, what came off the checks; on the screen for any day, and on paper):
  `docs/day-report.md`
- Sales over any days (one day, the 7 or 28 just gone, or any days up to 92, each figure beside the same
  days whole weeks earlier: net sales, checks, guests, the averages, a table's time, and the sales by day,
  hour, category and kind of order; each server's sales, checks, guests, average guest, voids, comps and
  discounts over the same days; and the days copied as a table for the accountant, a line a day with the
  tax, comps, voids and the money taken): `docs/sales-report.md`
- Dishes sold, best to worst (every dish over the same days, how many and for how much beside the days
  before, best or worst first, with the sizes it went out in and every choice made on it; a dish on the menu
  that sold none is listed too; and, where costs are typed, "Push or fix": each dish under Keep, Raise the
  price, Promote or Rethink, by how often it sells and what one leaves beside the dishes of its category;
  and a dish opens to its own last eight weeks in a row, how many sold, for how much, what one sold for
  and its food cost, and each of its sizes by itself; and to "Price", where a manager types what the dish
  sells for, each size, with what that would leave and the price that would meet the food cost aimed for):
  `docs/dishes-sold.md`
- What a dish costs to make (a manager types a cost for each size of a dish in the menu editor, or for
  every dish down one page, "All the costs on one page", or for one dish right under it in Dishes sold,
  "Cost to make", behind a manager's PIN, and for an option what one portion of it costs:
  the extra shrimp; Sales and Dishes sold then say what the dishes and each day cost and leave, with the
  food cost, the options a dish went out with counted in; no ordering screen is told, and a dish with no
  cost is left out, never counted as free): `docs/cost-per-dish.md`
- All the prices on one page (in the menu editor, every dish and size with a box that holds its price, to
  raise prices down the list and save them in one go; each line says what the price in its box leaves
  after the size's cost, and where a food cost is aimed for, the price that would meet it, with a filter
  for the sizes that are over; and every price raised by a percent when a manager asks for it there, or
  since 25 December 2026 lowered, or raised or lowered by an amount of money (50 cents on everything), for
  the whole menu or one category, rounded to the cent, to 25 cents, to the dollar or to the cents a price
  has now: the boxes show the raised prices to look over and type over, a price typed by hand stays, and
  nothing is kept before Save; after the dishes the page lists what each option adds, with a box for it,
  and the raise takes the options along by the same percent and rounding where a manager turns its switch
  on): `docs/prices-page.md`
- Lunch's own prices, raised too (since 28 December 2026 the prices a menu has of its own stand on that page
  as well, each in a box under the size it is a price of; a raise or a lowering takes them along, each
  reckoned from the price that menu has, unless a manager turns their switch off, or changes one menu's
  alone; they wait for a day with the other new prices, and are listed, printed and put back with the
  prices that changed; every one is shown before anything is kept): `docs/prices-page.md`, "The prices a
  menu has of its own"
- The prices that changed (after new prices are saved, one page lists each price that changed, what it
  was and what it is, a save at a time with the newest first: what a size sells for and what an option
  adds, in the order of the menu, with who saved and how many prices went up and down; a save prints
  where the bills print, to read from while the website's menu and the printed one are changed by hand;
  nothing is sent anywhere, and a save made at another terminal is a mark on Read again, never a line
  that comes in by itself): `docs/price-changes.md`
- New prices that start on a day (a manager types the new prices on the page of every price, or raises
  them by a percent, and instead of Save keeps them for a day picked on a calendar: until that day
  everything rings at the price it has, and as that day's service begins at 4 in the morning the hub puts
  them on the menu by itself, as a save "Prices that changed" lists with who kept it; what waits is listed
  behind the button "Start on a day" with its day, who kept it and every price now and from the day, to
  print and to take back before the day, and the button is marked with how many sets wait; a size or an
  option waits for one new price at a time, what is rung already keeps its price, and nothing is sent
  anywhere): `docs/prices-ahead.md`
- A price that waits, changed (in a set that waits for its day, a manager presses one price and types
  another, takes that one price out so that it stays as the menu has it, or moves the day the whole set
  starts, without taking the set back and typing every price again; the set says who changed it last and
  when, the hub keeps every change, a set that has started is not changed, and nothing is put on the menu
  before the day): `docs/prices-ahead.md`, "Changing what waits"
- What waits, beside each box (on the page of every price, a price that waits for its day says so in a
  line beside its box, with the amount and the day, and a heading says under its count how many of its
  prices wait, so a price typed and saved today over one that waits is no surprise on the day; the page
  only says it and changes nothing, and it says what waited when the menu was read, or what was done on
  "Start on a day" since): `docs/prices-ahead.md`, "What waits, beside each box"
- What waits, where a price is typed (the same line at the price box of a size on a dish's own page in the
  menu editor, in an option's row on its group's page, and in the price box of Dishes sold, which asks the
  hub at the press so that the line is in the box from the start; these pages only say it):
  `docs/prices-ahead.md`, "What waits, where a price is typed"
- Prices that end by themselves (new prices are kept with a last day beside the day they start, like New
  Year's Eve: on the first day the hub puts them on the menu and keeps the prices the menu had just
  before, and the morning after the last day those come back by themselves, as a save "Prices that
  changed" lists; from the first day on they wait in the list under "Prices come back", so the end is
  shown, can be moved, and can be taken back to keep the holiday prices; a set that waits can be given a
  last day, or lose it; and a hub older than this, which keeps no last day, is said so in a box):
  `docs/prices-ahead.md`, "Prices that end by themselves"
- Use holiday prices again (under the list of what waits, "Start on a day" lists the prices that were kept
  with a last day and whose days are over, the latest first: a manager opens one, sees every price it would
  set against the menu of today, presses Keep again and picks the new days, the last day set as many days
  on as the stretch ran; what is kept is exactly what was shown, as a set that waits like any other, so it
  can be changed and taken back before its day; a price the menu has already or a dish that is gone is
  left out and said so, a menu saved since the list was read keeps nothing, and nothing is kept before
  Keep): `docs/prices-ahead.md`, "Use holiday prices again"
- A name for a holiday's prices (new prices are kept for a day under a name, like New Year's Eve, typed in
  a box beside the days or left empty; the list of what waits, the prices that come back, the stretches
  whose days are over, the paper and "Prices that changed" say it beside the days; a set that is kept
  already is named, named another way or left with none from a "Name" button, a stretch and the prices
  that come back after it share one name, and "Keep again" takes the name along; a name changes no price
  and no day and is on nothing a guest sees): `docs/prices-ahead.md`, "A name for a holiday's prices"
- End holiday prices early (while holiday prices run, "End now" under the prices that come back ends the
  stretch before its last day: a box lists every price that comes back first, and the hub puts exactly
  those on the menu at once, as one save in the name of whoever pressed, or nothing where the menu was
  saved or the prices were changed since; the stretch is listed at once among what ended, to keep again;
  what is rung keeps its price, nothing is ended over changes in the menu editor that nobody saved, and
  nothing ends by itself but on the last day that was picked): `docs/prices-ahead.md`, "End holiday prices
  early"
- Start prices early (prices that wait for their first day are started today with "Start now" under the
  set, in place of typing each price again: a box lists every price first, and the hub puts exactly those
  on the menu at once, as one save in the name of whoever pressed, or nothing where the menu was saved or
  the prices were changed since; prices kept with a last day keep it, and the prices from before wait to
  come back after it as they do when a stretch starts on its day; what is rung keeps its price, nothing is
  started over changes in the menu editor that nobody saved, and nothing starts by itself but on the day
  that was picked): `docs/prices-ahead.md`, "Start prices early"
- Add to prices that wait (a dish that was forgotten joins the prices already kept for a day, in place
  of a second lot for the same day: at "Keep for that day" a box says what waits and offers to add the new
  prices or to keep them apart; added, they start and end with the others, under their name; nothing is
  added where those prices were changed since the box said them, and nothing is put on the menu either
  way): `docs/prices-ahead.md`, "Add to prices that wait"
- Put old prices back (under a save on "Prices that changed", "Put prices back" puts every price of that
  save back to what it was, after a box listed each one: a price goes back only where the menu still has
  what that save left, and what was changed again since stays and is listed with why; what goes back is
  one save in the name of whoever pressed, exactly what the box showed or nothing where the menu was saved
  since; holiday prices that are running are ended on "Start on a day" and not put back here; what is rung
  keeps its price, and the website's menu and a printed menu are not changed): `docs/price-changes.md`,
  "Put the old prices back"
- A food cost to aim for (a manager types the percent of its price a dish may cost, like 30, under
  Location; the page of every cost, a dish's own page and Dishes sold then mark each dish and size over it
  and say the price that would meet it; one number for the location, none to start, and a category that
  is not like the rest, the bar or the sushi, may have its own, and so may one dish, kept cheap on purpose
  or meant to earn more, typed under Location or right under the dish in Dishes sold, behind a manager's
  PIN, and a category's number is typed in Dishes sold too, over the list of the category picked, and
  the restaurant's own over the list of all the dishes, the first number of all with it; Dishes
  sold also holds each category's
  dishes together against its number, without a dish that aims for its own, and lists the categories by
  food cost, the furthest over first, each
  beside what it was in the days before, and one over its number with the dishes that put it there; Today
  names the categories over in the seven days before, each with whether it rose or fell since the seven
  before those, and Dishes sold says the food cost of each of the
  last eight weeks in a row, for all the dishes or for one category; it changes no price and no sale):
  `docs/food-cost-aim.md`
- Kitchen times (how long the kitchen takes over the same days, read off what the kitchen screens mark:
  the average ticket, the middle one, the longest and how many were late, beside the days before; each
  station, hour and day, the dishes from the slowest, and the longest tickets by name):
  `docs/kitchen-times.md`
- The guest list (every customer who ordered with a phone number in the last 12 months: visits, what they
  spent, the last visit and favourite dishes; the regulars, the guests who stopped coming and the new ones
  each a list; tags on a guest ("VIP") and their note, written there, and the tags shown to whoever takes
  that guest's call or order, on the call while it rings, on their reservation, on their line of the
  waitlist and, once they are seated from either, on the check of their table, with the party's name and
  the note of the reservation or the party, and on the floor map, where the table says the party's name
  and a star for a tagged guest; a party goes with its dishes when two tables are made one check; every
  guest of a check has the visit, a seated party that left a number too, and the check's money counts for
  the one who pays, said with a tap on a name on the check, or afterwards from the guest list where nobody tapped; a walk-in's number is typed on the check of their table or their bar tab, and they are a guest of the list and earn points too; a guest who only booked a table is tagged from the reservation or the waitlist with a
  manager's PIN, and is in the list from then on, before their first order; a guest's name, e-mail and
  address are put right in the list, where what is typed stands over what the orders say, a guest is
  added by hand with a number and a name, the list stands by name too, and it has a button of its own
  in More; for a manager):
  `docs/guest-list.md`
- Points (the guest who pays a check earns points on it, so many a dollar of what it came to before tax,
  less comps and discounts, once the check is closed; the rate, what earns and how long points last are
  the owner's settings under Location, and nobody earns until a rate is set; a number that is new earns
  a bonus the owner sets with its first paid check, once, and none until a number is set; a guest who
  stayed away for the days the owner sets, 60 to start, earns a bonus the owner sets with the check they
  pay the day they come back, and none until a number is set; where one is set, the guest list says the
  bonus that waits beside each guest who is away that long today, and lists them, for whoever rings them
  up, and nothing is sent to anybody; the order of a guest who is back says the bonus that is due them,
  on the to-go form, where their number is typed on a check and beside them at the table, for whoever
  takes the order to say, and the order of a number that is new says the bonus for a first visit the
  same way; before a party sits, the host's book and the waitlist say either bonus on a reservation of
  today and on a party that waits, a count for the host to say at the door; a check opened
  on the days and in the hours the owner picks earns double, or 1.5 or 3 times, on all but alcoholic
  drinks, and every day earns alike until a slow time is added; a single date the owner adds, such as a
  snow day, earns more the same way on that day alone, and none does until one is added; a date the
  owner ticks Every year, such as the day the restaurant opened, stays and earns more on that day of
  every year, and none comes back until one is ticked; where the owner
  turns that on, a bill that says what its check earns also names those slow days, "Double points on
  Mondays", and the dates to come, each with the name the owner typed for it where there is one ("Double
  points on Our birthday, Fri, Nov 20"; no date has a name until one is typed), and a slow time says
  the one typed for it first ("Early bird: double points", with its days under it; none until one is
  typed); shown in the
  guest list, at
  the table beside a seated guest and on the to-go form; where the owner set what points are worth, the
  points of the guest whose number is on a check take money off it, as a discount called Points that the
  bill, the check's history and every report show, with a manager's PIN unless the owner says otherwise
  and nothing off alcoholic drinks unless the owner says so; a guest trades points for one of a dish the
  owner listed with what it costs in points, as a discount called Points on that dish, and nobody trades
  until a dish is listed; where the owner turned it on, the bill
  says how many points the guest who pays has, what they are worth and what the check earns, names the
  listed dishes those points already get or how many more the nearest one takes, and the
  bill of a check with no guest on it says what the check would earn and asks for a phone number, each
  a switch of its own; and a manager gives a guest points or takes some away by hand from the guest
  list, with a reason and their PIN, each change kept for good in a list): `docs/points.md`
- Contests for the staff (a manager sets one up: the most sales, or the most of a dish or a category, over
  some days, for the roles that take part; the hub adds the board up from the checks; each person sees their
  own place and who is in front, and every number only where the manager says so; it changes no sale and no
  pay): `docs/contests.md`
- Notes for the shift and the manager's log (a manager's note comes up once for each person after they
  sign in: the specials, what is out; a manager sees who has read it; the managers' own log is kept by
  subject, searched, and struck out, never deleted): `docs/shift-notes.md`
- The to-go question (before a to-go order is sent the screen asks once what goes in the bag: chopsticks,
  forks, napkins or nothing; the answer prints on the takeout station's ticket; a manager words it, lists
  what it offers or turns it off): `docs/to-go-question.md`
- Labels for the bags of a to-go order (Labels beside the total asks how many bags the order went into and
  prints a slip for each at the takeout station's printer: the number and the name, BAG 2 OF 3, DELIVERY,
  when it is due; no phone number, no address, no dish; nothing prints by itself and nothing is written on
  the order): `docs/bag-labels.md`
- Bags (one to-go order that leaves in several bags: Bags on the order's bar, each dish rung into its bag
  the way a table's dish is rung in on a seat, a bag named when somebody wants; the check, the takeout
  station's ticket, the pack sheet and the labels say which dish goes in which bag; one order, one total,
  one payment): `docs/bags.md`
- One-tap notes to the kitchen (the words typed on a dish again and again, as buttons over the dish's note:
  Rush, Split for 2; a manager keeps the list; the ticket prints them as it prints a typed note):
  `docs/kitchen-notes.md`
- Dish names in Chinese on the screens (each person picks, under Display, which name of a dish they read:
  English or 中文; the menu's tiles and the check follow it and it follows them to every screen; what is
  recorded, the bill and the kitchen's tickets do not change): `docs/dish-names.md`
- The waste log (food that was made or bought and not sold: what it was, how many and why, with a reason
  from the location's list; struck out, never deleted; a manager reads it by reason, by dish and by day; it
  is beside the sales and never part of them): `docs/waste-log.md`
- The pickup board (a screen facing the pickup shelf lists the to-go orders being made and the ones ready,
  by number and first name and nothing else; a switch on the device, the board standing where the sign-in
  pad stands, with Staff in its corner for the pad): `docs/pickup-board.md`
- The guest display (a screen turned to the customer, linked in its Settings to the screen the order is
  taken on, shows the order open there as it is rung up: the dishes with their choices, the tax, the total,
  what was paid and the change, as the bill says them and worked out on the hub; the restaurant's name and a
  welcome while no order is open, a thank you when a paid one is left; the guest is greeted and thanked by
  first name, and welcomed back when their number ordered before; under Location › Guest display a manager
  may have it suggest a tip, up to six percentages or dollar amounts on a small check, for every display or
  one display its own; amounts to read, or buttons the guest taps to put the tip on the check, with a "No
  tip" button or without; nothing else on it can be tapped but Staff): `docs/guest-display.md`
- Kitchen screens (a screen at a station lists what the station has to make, in the words of its paper
  ticket, coloured by how long it has waited; a tap marks a dish made and Recall brings a finished ticket
  back; a mark changes nothing of the check; the paper prints as before; the pass shows each ticket whole
  with what every station has made, and All day counts the dishes still waited for; what the cooks mark
  reaches the servers: "ready" under the dish on its check, a strip with Went out, and a badge on the
  table on the floor map; a screen chimes when a ticket comes in; where a manager turns it on, the
  packer's last Done or the pass's last Sent out marks a to-go order Ready, which texts the customer, and
  the button says so before it is tapped): `docs/kitchen-screens.md`
- Catering orders and the orders ahead (a to-go order for any later day, with the guests, pickup or
  delivery, the address and a note; a deposit with the rest still due, and Pay for the rest; the list of
  checks says the day and what is left to pay; Orders ahead lists what was promised for a later time by
  day, with what was paid on each; each day's prep list adds its dishes up by station, on screen and on
  paper; a catering order prints a pack sheet with its tickets, every dish with a box to tick):
  `docs/catering.md`
- Online orders (a pickup or delivery order placed on the restaurant's GloriaFood site and accepted there
  goes on the POS by itself, as a to-go order with the website's prices, promotions, fee, tip and payment,
  and its kitchen tickets print; GloriaFood sends it the moment it is accepted, through a push door that
  is the only thing of the hub reachable from outside, `hubctl online push key`, and the hub also asks
  every minute as the net under that, `hubctl online key`, or this moment when a manager presses Ask now;
  an order that came both ways is one order; one that cannot go on prints a slip and is listed; what the
  website took is its own row, Paid online, in the day's money; a table booked on the website goes into
  the reservation book, once, marked online): `docs/online-orders.md`
- Orders from the old DOS POS (the old terminals stay where orders are rung in; a 16 KB DOS program on their
  network sends each new or changed order down a serial cable, never copying the file and never holding it
  open, and each order becomes a check here within a second or two, dishes by the old POS's codes and
  modifiers by its kitchen labels, at its prices and under its own number, so this POS prints every ticket;
  `hubctl oldpos on`; built and tried on a real day's file, not yet beside the real POS; where the old POS
  runs as DOSBox-X stations on the hub's own computer, the hub reads their folder read-only instead, and the
  orders print nothing here because the stations print their own: `hubctl oldpos on <WELLGIN folder>`):
  `docs/old-pos-orders.md`
- A check's history (every step of one check, oldest first: who did it, at which screen and when, who
  approved, and the picture taken with it; for a manager, from the check, The day or the voids report):
  `docs/check-history.md`
- Desk phones linked to screens (a call taken on a desk phone opens the caller's order on its screen; the hub's
  link to the PBX): `docs/desk-phones.md`
- Recorded calls on a phone order (the PBX's own recordings of the calls with the order's number, listed on
  the order and played back behind a PIN; the steps for stereo recordings on FreePBX and for telling callers
  they are recorded): `docs/call-recordings.md`
- Nothing shifts by itself (the owner's rule for every screen: nothing drops in or goes away in a way that
  moves the rest of the screen; trouble with the hub is said in the top bar, which turns red, and a line
  that may appear under a box has its room from the start; what is done and what is left):
  `docs/nothing-shifts.md`
- The web dashboard (one page in any browser on the restaurant's network, at the hub's own address with
  `/dashboard` after it, behind a manager's or an owner's PIN: Now, the night as it stands with what needs
  somebody and one-tap actions; Sales, any one day in full; System, the printers, screens, connections and
  whether each key is set; Settings, fifteen of the location's settings behind one Save bar; made for a
  phone and an office computer alike, light and dark; served by the hub, nothing installed, nothing from
  another server, not reachable from outside the restaurant): `docs/web-dashboard.md`
- A copy of the whole hub on another computer (every hour to a Mac of the restaurant, locked with a recovery key that
  is on paper; two weeks of days and a year of months of them; a new computer that becomes the hub that is gone with
  one command, and that undone; a red dot for a manager when none has got away for three days): `docs/hub-copies.md`
- Keeping a hub (a backup of the database every night, root's alone and whole or not there; a backup put back after
  asking, and that undone; an update that backs up first,
  waits for the API and goes back by itself when it does not come up, and `hubctl rollback`; which networks
  reach the API, by a rule Docker heeds; the services kept apart on three networks and held in; how the
  pinned versions are moved): `docs/hub-operations.md`
- Setting up a Mac for development (Xcode, Flutter, Android Studio, the backend, SSH to the hub and the PBX;
  what to copy from the old Mac and what to install fresh): `docs/developer-mac.md`
- Competitive review against Toast, Square, Clover, Lightspeed and TouchBistro (1 Nov 2026): `docs/competitive-review-2026-11-01.md`
- Phase 0 plan and spike status: `docs/phase0/README.md` and `spikes/`
