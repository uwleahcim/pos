# The guest display

A screen turned to the customer that shows their order as it is rung up: each dish with its choices and
what it comes to, the tax, the total, and what was paid. The customer at the register reads along instead
of asking what that came to. It greets them by name, welcomes back a guest who has been here before, thanks
them by name when they have paid, and, where the location turns it on, suggests a tip under the total.

It is any device that runs the app: a tablet on a stand beside the register, a second screen on the Mac's
counter, a phone. It is **linked to one other screen**, the one the order is taken on, and shows whatever
order is open there. Nobody is signed in on it. It is off on every device to start.

## What the guest sees

**While an order is open on the linked screen**, that order, as the printed bill would say it:

- At the top, large, the greeting: **"Welcome back, Linda"** for a guest who has been here before,
  **"Welcome, Linda"** for one who has not (see "Greeting the guest by name" below). Under it, smaller,
  what the order is: "Order #7", "Table 12", "Bar tab".
- Where the POS has no name it can greet with, the order alone, as before: "Order #7 · Linda", "Table 12",
  "Bar tab · Sam".
- Each dish: how many, on a small badge; its name, what it comes to. Under it its choices, with their price
  where they have one ("Brown rice +1.00"), and a comp or a discount on the dish by its name.
- On a card of their own, in the theme's colour: the **subtotal**, each discount and charge, and the tax as
  one line ("Sales tax 7%").
- The **total**, the largest thing on the screen.
- Once money was taken: each payment, the change of one paid in cash ("50.00 handed over, 7.20 change"),
  and what is still **due**, or a tick and **"Paid in full. Thank you, Linda!"** ("Paid in full. Thank
  you!" for a guest with no name). **The whole card turns green as the order is paid in full**, so the
  guest sees it from where they stand, before they read a word.
- Where the location suggests a tip (see "Suggesting a tip" below): under the total, **"Suggested tip"**
  and each percentage with what it comes to, side by side ("18% $8.15", "20% $9.06", "25% $11.33"), and
  under them what they are percentages of ("On $45.30 before tax"). Up to four stand in one row, five or
  six in two rows of three. On a small check they are dollar amounts ("$1", "$2", "$3"). After them stand
  the round-ups the location picked, each the total it comes to over the tip ("To $45" over "$2.20").
  Where the guest taps, the heading is **"Add a tip?"**, each suggestion is a button, and a **No tip** button may stand
  under them.

A dish rung in on the linked screen is on the display a moment later, and the list goes to it, so the dish
the guest just asked for is the one in view. **It rises a little as it comes and stands lit for a moment,
and the total rolls to its new figure**: the guest sees their dish land and the total answer it. A dish
whose count went up is lit again. The dishes an order came up with stand still, and so does everything on a
device set to reduce motion (`motion.md`, "What comes to a screen that is watched"). On a wide screen lying
down the dishes are on the left and the card with the total stands beside them; on a phone, or a tablet
standing up, the card is under the dishes and stays in view however long the order is. Everything grows
with the screen, up to a television turned to the guest.

**While no order is open there** (the list of checks, the floor, any other screen), the restaurant's name
and "Welcome", under the restaurant's mark: a soft shape in the theme's colour with the first letters of
its name on it ("China Sky" is "CS"). The name is the one typed under Location › Restaurant details
(`restaurant-details.md`), or the location's name until any was typed there; with neither, "Welcome"
alone under a wave. The mark is drawn from the name; it is not the restaurant's logo ("Not built").

**An order that was just opened and has no dish yet** greets its guest by name already, large in the middle
of the screen: "Welcome back, Linda", with the restaurant's name under it. That is the moment a caller's
order is opened from their card, or a number is typed on a new order. With nobody to name, the welcome
stays as it is.

**When a paid order is left**, a heart on green springs in over **"Thank you, Linda!"**, under it "We hope
to see you again soon." and the restaurant's name, for eight seconds; then the welcome for the next guest. ("Thank you!" for a guest with
no name.) The next order's first dish cuts it short. An order left unpaid just goes.

**Nothing else of an order is on the display.** Not who the server is, no phone number, no address, no
family name ("Linda Chen" is "Linda"), no tag and no note on the guest, not the organisation or the
certificate of a tax-exempt check, no note to the kitchen, no course, no seat. The numbers are the hub's,
the same the bill prints: the display adds nothing up.

Nothing on it can be tapped or changed, and nothing on it takes a payment or a signature. The suggested
tips are amounts to read, unless a manager turned on tapping for that display (see "Guests tap" below):
then a tap on a suggestion puts that tip on the check, and that is all a guest can do on it.

## Greeting the guest by name

The name tells the guest the order on the screen is theirs, and "welcome back" that they are known here.
Nothing has to be turned on: the display greets whoever the POS already knows.

- **Who is greeted.** The guest who pays the check, as the guest list has it (`guest-list.md`): the name
  on the order (a to-go order's, a phone order's, a tab's), or at a table the party that was seated from
  the reservation book or the waitlist. A table with several parties greets the one who was said to pay;
  with nobody said, nobody by name.
- **What they are called.** The first name: "Linda Chen" is greeted as Linda. With a title, the title and
  the last name: "Mr. Wong", "Dr. Patel". A name typed in small letters or in capitals is written as a name
  ("linda" and "LINDA" are Linda); one typed with care ("McKay") stays as it is.
- **Nobody is greeted by a wrong name.** "Walk in", "Guest", "Table 5", "#12", "DoorDash" and the like are
  what gets typed where a name goes when nobody gave one: the display then greets nobody by name.
- **"Welcome back"** is said when the guest's phone number ordered here before this order, or sat at a table
  here before. It needs the number on the order: a name alone is never taken for the same person. A number
  that ordered before with no name on it is greeted "Welcome back", without a name.
- A voided order of the past does not count as a visit.

## Suggesting a tip

Off until a manager turns it on: **Location › Guest display**.

- **Suggest a tip**: the switch. Off, the display says nothing about a tip.
- **Percentages**: one to six whole percentages, 18%, 20% and 25% to start. A box left empty suggests one
  fewer. The dialog says what they come to on a $50.00 check before it is saved.
- **Round the total up**: **To the next $1**, **To the next $5**, **To the next $10**, any of them, none
  to start. Each is one more suggestion after the percentages: the tip that brings the total, with tax,
  up to that round figure. On a total of $42.80 they are $0.20 (to $43), $2.20 (to $45) and $7.20 (to
  $50). They go by the total with tax whatever the percentages are of, and stand on a small check too,
  after its dollar amounts.
  - A total that is round already goes to the next one: $40.00 to the next $5 is $5.00, to $45. A tip
    of nothing is no suggestion.
  - Two that come to the same total are one suggestion: on $44.30 the next $1 and the next $5 are both
    $45, so the display shows $0.70 (to $45) once, and $5.70 (to $50).
  - With the percentages, six suggestions at most, and six with a small check's dollar amounts: four
    percentages and three round-ups are one too many, and the dialog says so before Save.
- **A percentage of**: **the check before tax** (the food and drink, less comps and discounts: no tax and
  no charge in it; the start) or **the total with tax** (the total as the guest reads it, with tax and
  with a charge such as a delivery fee).
- **Small checks**: on a check under an amount (**$10** to start), the display suggests dollar amounts
  instead of percentages (**$1, $2 and $3** to start; one to six of them), because 18% of a $3.50 coffee
  is 63 cents. "Small" goes by what the percentages would be of: the check before tax, or the total. Empty
  the box and no check is a small one.
- **Guests tap to add the tip** and **A "No tip" button**: see "Guests tap" below. Both off to start.

Saved, the guest displays follow at once. The amounts are worked out on the hub, to the cent, like every
other figure on the display. A bill whose layout carries a tip guide (the editor of the paper layouts,
"Suggested tips & signature", where **Round the total up** has the same three) says the same amounts for
the same percentages and round-ups of the same check, the round-ups as "To $45: $2.20": both
round by the rule of the check they are for (`rounding.md`; `pos.money.cents`), and
`test_a_bill_suggests_the_tip_the_guests_display_suggests` holds the two together.

**No tip is suggested**

- on a check that already carries a gratuity: the gratuity added for a large party, the tip of an online
  order, or the tip this guest already tapped. Nobody is asked twice;
- on a check with nothing to tip on (everything on it comped);
- once the check is paid in full.

On a check that is part paid the amounts stay those of the whole check, not of what is still due.

### Each display its own

The settings above are **Every display**: what a guest display follows unless it has its own. Beside that
chip the dialog lists each guest display the hub knows of, by its device name. Tap one and turn on **Its
own tip suggestions**: it starts as a copy of the location's and is then set like it, whole: its own
switch, percentages, round-ups, small checks, tapping and "No tip". So the tablet at the counter can ask with buttons
while the screen over the bar only suggests, or suggests nothing.

- A display is listed once the hub has heard from it: open it as a guest display, then open the dialog.
  The hub forgets which displays it heard from when it restarts; one with its own suggestions stays listed.
- Turn **Its own tip suggestions** off again and the display follows Every display.
- The Location row says how many displays have their own.

### Guests tap

With **Guests tap to add the tip** on, each suggestion on that display is a button.

- **A tap puts that tip on the check**: a line "Tip" with the amount, under the subtotal, and the total
  with it. It is a gratuity like the tip of an online order: not taxed, counted with gratuities in the
  reports, printed on the bill. The register shows it the same moment.
- **The display then says** "Tip of $9.06 added. Thank you!" with **Change** beside it: a tap takes the
  tip off again and brings the suggestions back, until the check is paid.
- **Staff take it off** on the register like any charge: tap the Tip line on the check. No manager needed.
- **A "No tip" button**, where it is on, stands under the suggestions. A tap puts them away and nothing is
  written on the check; a quiet **Add a tip** stays, for a guest who tapped it by mistake.
- **No money moves on the display.** The tip is a line of the check, paid with the rest of it the way the
  check is paid today. Card payments in the POS are still parked.
- Whatever percentage was tapped, the check keeps the dollar amount: a dish added afterwards does not
  change a tip the guest already chose. They can tap Change.
- A display with tapping off only shows the amounts, as before: turn it on only for a screen the guest
  can reach.

## Turning it on

1. Start the app on the register's screen, so the hub knows it.
2. On the device that faces the guest: **Settings › Guest display**. The screens the hub hears from are
   listed by their device names ("mac1", "ipad1"). Tap the register's, then **Save**.

From then on that device shows the guest display whenever nobody is signed in on it, where another device
shows the sign-in pad. Each device keeps its own link. Tapping the picked screen again, then **Save**, makes
it an ordinary screen again.

A device is one thing only: a guest display, the pickup board (`pickup-board.md`) or a station's kitchen
screen (`kitchen-screens.md`). Picking a screen to face takes the other two away, and turning either of
them on takes the link away.

Several displays can be linked to one screen. A screen cannot be linked to itself.

Set the device itself never to sleep and keep it on its charger: the app does not hold the screen awake.
(iPad: Settings › Display & Brightness › Auto-Lock › Never. Mac: System Settings › Lock Screen. Android:
Settings › Display › Screen timeout.)

## The staff's way in

The device is still a POS screen.

- **Staff**, small in the bottom corner, brings up the sign-in pad. A PIN signs in as on any screen.
- The pad has **Guest display** in its bar (an icon on a phone) to go back, and **a pad nobody touches for
  a minute goes back by itself**.
- **Signing out** puts the display back.
- **If the device locks itself when idle** (`idle-lock.md`), the display comes over what was open.
- Beside Staff the display says what it is linked to ("Linked to mac1"), and in red what is wrong when
  something is (see below).

## Good to know

- **It shows whatever order is open on the linked screen**, whoever's it is. A cashier who opens another
  customer's phone order, or a table's check, shows that order to the guest standing there for as long as
  it is open. Link a display to a screen that rings up the guests in front of it.
- **A table with several checks shows the whole table**, as the bill for the whole table does, not one
  guest's part.
- **Nobody signed in on the linked screen, nothing shown.** When the register signs out, or locks itself
  for standing idle, the display goes to the welcome although the order is still open under the pad. It is
  back when somebody signs in again.
- **The linked screen switched off or closed**: the display greets, and says in its corner "Linked to mac1,
  which is not on." A screen the hub has not heard from for a minute counts as off.
- **With the hub away** the order stays up for ten seconds (a hub that restarts is back sooner), then the
  display greets and says "The hub is not answering." A guest is not shown a total that may be behind. It
  catches up by itself.
- **Before the hub is updated** the display greets and says "The hub is older than guest displays: update
  the hub."
- **The camera signs nobody in while the display shows**, whoever stands in front of it, as at the pickup
  board: the guest's face is no business of the POS. Tap **Staff** first.
- **Leave Phone off on this device.** A call ringing shows the caller over every screen of a device that is
  a phone, and it would show over the guest's.
- **A guest who can touch the screen** can tap Staff and reach the pad and the device's Settings, as on any
  screen where nobody is signed in. Nothing of an order is behind either without a PIN.
- **The link goes by the device's name** (Settings › Device name). Rename the register and the display has
  to be linked again.
- **The name is read by the room.** Whoever stands at the register may not be whose order is open: a
  cashier who opens Linda's phone order while Sam is paying shows "Welcome back, Linda" to Sam. It is the
  first name only, and never the number.
- **A guest is known by their phone number.** A walk-in who gives a name and no number is welcomed by name
  and never "back"; ask for the number (it is also what earns points) and the next visit says so.
- **A display's own tip suggestions go by its device name too.** Rename the display and it follows Every
  display until its own are set again under the new name.
- **A tap needs nobody signed in**, like the rest of the display. All it can do is put one of the suggested
  tips on the check a register has open, where staff see it at once and can take it off.
- The display is in English. A name is written as a name ("linda" is Linda); nothing else is changed.
- Not tried on the real devices from here.

## Not built

- Paying or signing on the display. (Payments are parked.) A tapped tip is a line on the check.
- A tip of the guest's own amount, typed on the display: they pick one of the suggestions.
- A word on the register that the guest tapped "No tip": the check simply has no tip line.
- Tips suggested for some kinds of order only (to-go and not tables, say): the switch is for every check.
- The guest's points, or how many visits they made, on the display.
- A birthday or another tag of the guest on the display: tags are the staff's.
- The restaurant's logo, pictures of the dishes, specials or adverts while nothing is open.
- A switch on the register to hide an order from the display.
- Chinese on the display.
- Asking for a phone number or points on it.
- One guest's part of a split table.
- A web page for a screen with no device running the app behind it.

## For developers

- What the calls answer is written down as types (`backend/src/pos/api/answers/display.py`:
  `GuestDisplay`, `Displays`, `ShowingSaid`, `TipTapped`), and every test that reads one holds it to them
  (`answers.md`). The amounts are words written for the guest, with a comma in the thousands, and are not
  declared as money.
- **The linked screen says, the display reads.** Every running app tells the hub which order its order
  screen has open: `POST /guest-display/showing` `{device, order_id | null}` (`Showing` in
  `lib/guest_display.dart`, started by `main.dart`; `OrderScreen` calls `open` and `close`). It is a help
  and no more: no failover, never a reason to call the hub away, said again whenever the hub is found
  again, "nothing" when the app starts, and "nothing" while nobody is signed in.
- The hub keeps it in memory (`Showing` in `backend/src/pos/guest_display.py`): the last word of each
  screen, dropped when `DevicesSeen` has not heard that screen for a minute. A change is told on the feed
  as the topic `showing`.
- `GET /guest-display?of=<device>` answers `{of, known, head, showing, order, guest, left}`. `order` is
  `guest_view(bill_for(check_for(...)))`: the printed bill's own figures as data, minus what a guest has no
  business reading; null for an order with no dish, a voided one, or one not at the hub yet. `head` is the
  bill's heading lines. `left` is the order that screen had open before, whether it is paid in full now
  and what to call its guest (`name`): an order paid and left in one tap is thanked for, by name, although
  no read saw it paid. Needs nobody signed in; answers 304 while nothing changed.
- **The greeting.** `guest` is `{name, back}` or null (`host` in `backend/src/pos/api/guest_display.py`,
  `host_view` and `greeting_name` in `backend/src/pos/guest_display.py`). The guest is `payer_of` the
  check, as the guest list has it; `back` is read from the log's index (`store.index(phone=)`: an earlier
  order that is not void) and from `check_guests.of_phone`, and kept for a minute per order and number,
  since a display reads again with every dish. It is there before the first dish. What is no name is in
  `_NO_NAMES`, a title in `_TITLES`. The app words it in `guestGreeting` (`lib/guest_display.dart`).
- **The tips.** `order.tips` is `{base, of, rows: [{percent, amount}], tap, no_tip}` or null (`tips_of`):
  worked out on the hub from the check (`subtotal` less `discount_total`, or `total`) and the rules the
  display follows; null with a gratuity charge on the check, nothing to tip on, or the check paid in
  full. Where `of` is under the rules' `small_under`, the rows are the rules' `small_amounts`, each with
  `percent` null. The setting `guest_display` (`clean_guest_display` in `pos.guest_display`) holds the
  location's rules (`tips`, `tip_percents`, `tip_base`, `tip_tap`, `no_tip`, `small_under`,
  `small_amounts`) and `devices`, a display's own whole set by its name (casefolded); `rules_for` picks.
  `GET`/`PUT /settings/guest_display` (manager token) reads and writes it (a PUT that names `devices`
  replaces them all); a save is told on the feed as `settings`, which the display reads again on.
- **Which display is asking.** A display reads `GET /guest-display?of=<screen>&by=<its own name>`; `by`
  picks its rules and is how the hub knows the displays there are (`GET /guest-display/displays`: heard
  from since the hub started, plus the ones with rules of their own). Without `by`, the location's.
- **A tap.** `POST /guest-display/tip` `{of, by, order_id, percent | amount | none | change}`, no sign-in.
  Taken only where the rules of `by` say `tip_tap`, for the order open on `of`, while it is open and not
  paid in full, and only for a suggestion offered now (`offered`): the hub works the amount out itself.
  It writes a `charge` operation as the device `guest` (`tip_ops`: `charge_id` `guest_tip:<n>`, code
  `guest_tip`, kind `amount`, `tax_class` `gratuity`, `gratuity` true), the way the Shipday follower
  writes its own (`Clock`, `store.append`, `feed.poke`); `change` writes `remove_charge` (`tip_off_ops`).
  A tip is told apart by its charge id, not its code: a staff removal replayed first leaves only the id.
  "No tip" is kept in memory per order and told as `showing`. `order.tip` is `{amount}` (the tapped tip,
  or null for "No tip") while it can be changed. 409 `no_taps`, `not_showing`, `not_open`, `paid`,
  `not_offered`; 503 on a hub that stands by.
- In the app: `GuestTips`, `GuestOrder.tip`, `GuestDisplayRules` (with `devices` and `of`),
  `PosApi.guestDisplayRules`, `saveGuestDisplayRules`, `guestDisplays` and `guestTip`,
  `lib/screens/guest_display_dialog.dart` (Location › Guest display; one `_Form` per set of rules).
- **What is news.** `_fetch` in `guest_display_screen.dart` compares each read with the one before:
  `_watched` (the order shown was on the screen already) and `_freshFrom` (its dishes from this one on are
  new). Only then does a dish rise (`Fresh`), a tick or a heart spring in (`ShapeBadge.arrives`); the total
  is a `Rolling`. The three are in `lib/screens/moment.dart`. `monogram` (`lib/guest_display.dart`) makes
  the letters of the mark.
- `lib/screens/guest_display_screen.dart`: `GuestDisplayScreen`. It reads when the feed says `showing`,
  `settings`, the order it watches (or the one left within the last five seconds, whose payment may still
  be on its way), or everything; every two seconds while the feed is away, every thirty otherwise. It draws
  again only when the answer changed.
- `Settings.guestDisplayOf` (the preference `guest_display_of`), `Settings.guestDisplay`,
  `saveGuestDisplayOf`; `Settings.stands` covers it, so `StandingGate` shows it where the pad stands and
  `FaceSignIn.standing` keeps the camera from signing anybody in.
- Tests: `backend/tests/test_guest_display.py`, `apps/pos_app/test/guest_display_test.dart`,
  `apps/pos_app/test/moment_test.dart`.
