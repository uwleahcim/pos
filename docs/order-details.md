# Orders that open with nothing asked

**To go**, a free table and **Tab** each go straight to the order. No box comes up first: what used to be
asked before an order opened is now a line of boxes on the order itself, filled in whenever it suits, during
the call, at the end of it, when the customer comes for the food, or the next day. A name is never needed.

Since 29 November 2026 (the owner: "instead of a pop up requiring some information to be fill out, just go
straight into the order screen with fields available to edit. Allow name is be empty, but can be filled out
at end of call or when they pick up (or next session). Same for seating and opening tab."). Hub and app:
update the hub first, then the apps. Nothing to turn on.

## A to-go order

Tap **To go**. The order screen is up at once, with the menu ready to ring in.

Across the top of the order, under its title, is one line:

- **Name** and **Phone**: two boxes. Type in either at any time. Both may stay empty.
- **When it is for**: **ASAP**, a few times from now, and **Later** (see "When it is for" below).
- **The arrow** at the end of the line opens the rest of the details, and closes them again. They lie over
  the top of the check and the menu while they are open, and nothing else on the screen is blocked: a dish
  can still be tapped beside them (and that tap puts the details away, see "Put away by a touch elsewhere").

**The bar over it names the order** by its number, the customer and when it is for: "#62 Linda Chen ·
6:05 PM". Where the bar has no room for all three it says less, and never half a name (since 2026-12-27; a
phone cut it to "#62 Linda Chen ·..."): "#62 Linda C · 6:05 PM", then "#62 · 6:05 PM" on a phone, whose
line under the bar has the name, then "#62" on a small phone with large type. An order for another day
gives up its day before the name, a closed one says "closed" in each of them, and one the hub has not
numbered yet is "To go · 6:05 PM" there (`_takeoutTitles`).

Under the arrow is everything the old form asked, and it works as it did there:

- **Email** (see "An email address" below).
- What the restaurant knows of the number: the customer's name, how often they ordered, their tags, the
  note about them, their latest orders with **Same again**, and the tables they have booked
  (`customers.md`, `reservations.md`).
- **Counter**, **Phone** or **Catering**, the language of the texts, and **Book a table** while the order
  is by phone.
- **Pickup** or **Delivery**, with the address, the note for the driver and the delivery fee
  (`delivery.md`).
- On a catering order, its day and time, its guests and its note (`catering.md`).

**Nothing has a Save button.** A box is kept when it is left, when Enter is pressed in it, when the details
are closed, and when the order is left or sent. A chip (the channel, Pickup or Delivery, a delivery fee)
is kept at the tap. Whatever was typed and not kept yet is written before the next dish goes on the order,
so the kitchen never has a dish ahead of the name that was typed before it.

One fee waits for the details to close: on an order that carries a fee no button can put back (the one the
website charged, or a price the list no longer has), a tap on another price is kept when the details
close, and a tap on the order's own fee before that takes it back.

### Put away by a touch elsewhere

Since 4 December 2026 (the owner: "address fields should collapse if clicked outside"). App only.

**A touch anywhere else on the screen puts the details away**, as the arrow does: on the menu, on the
check, on the bar at the top. What was typed in them is kept, exactly as when the arrow closes them. The
touch still does what it does where it landed: a dish that was tapped goes on the order, a category opens,
the back arrow leaves. Nothing has to be closed first.

What is not "elsewhere", so the details stay out:

- The details themselves and the line over them (the name, the number, when it is for).
- The list of addresses under an address being typed, the list of states, and Paste and the handles of a
  selection: they belong to the box being typed in.
- A box that came up over the screen: the day, the time.
- The strip over the line ("Delivery · no address yet") and the **Pickup / Delivery** chip over the menu:
  both open the details, so a tap on either leaves them open.

The keyboard goes with the details. A box of the line that had the cursor (the name, the number) gives it
up at a touch elsewhere too, on a tablet and a phone as it always did on a Mac.

**The details come out from under their line and fold back into it**, and the arrow turns as they do, so
it is plain where they came from and where what was typed went. It takes about a third of a second to come
out and a fifth to go. Nothing else on the screen moves for it (`nothing-shifts.md`, "Motion"). A device
set to reduce motion (Settings, Accessibility) shows and hides them at once.

**What is asked in the details stays in its groups.** How the order came in (**Counter**, **Phone**,
**Catering**) is one group, the language (**English**, **中文**) another, how it leaves (**Pickup**,
**Delivery**) a third. A row too narrow for two of them puts the second under the first, whole. So a phone
has two rows, how it came in and then the language beside how it leaves (three rows until 2026-12-27, the
two short ones half empty), and a tablet has two as well. **Book a table** comes with **Phone** and goes
with it, so it stands at the end of a row, and nothing moves for it.

### When the order becomes an order

Looking is free. **To go** opens the screen, and nothing exists on the hub yet: no order number is used
up, and the list of checks does not grow.

- **The first dish opens the order**, with whatever its details say at that moment.
- **Leaving it with something said of the customer opens it too**: a name, a number, an email address,
  an address, a time it is for, a delivery. It is in the list of checks to come back to.
- **Leaving it with nothing on it and nothing said is leaving nothing.** So is a call that turned out to be
  about a table (**Book a table**).

What the hub or the phone filled in by itself does not count as something said: a call that is picked up
opens an order with the caller's number and name in it, and leaving that order untouched leaves nothing
behind.

### What is still asked, and when

Three things the kitchen or the driver cannot do without are asked for **when the order is sent** (**Send**
or **Pay & send**), not before it opens. The order is not sent, its details open, and a line at the bottom
of the screen says which:

- A **delivery** taken here with no address: "Type the address it goes to."
- A **delivery** where the location charges a fee and none is picked: "Pick the delivery fee." (or "Type
  the delivery fee." for a custom fee with no amount).
- An order for **Later**, or a catering order, with no time: "Pick the time it is for." A time that has
  passed on an order the hub already keeps for later says "That time has passed." For these the arrow
  stays shut: the day and the time come out on the line itself, under the buttons (a catering order's are
  under the arrow, with the rest of its event).

Dishes can be rung in all the while. An order that came in from the website is sent as it came.

## When it is for

Since 29 November 2026 a to-go order says when it is for with **buttons on the order itself** (the owner:
"instead of a for later toggle, provide ASAP, 15 minutes, 30 minutes, 1 hours, and later. The preset times
can edited in settings", and "make that information visible in the order screen instead of hiding in the
drop down menu"). The **For later** switch under the arrow is gone.

The buttons are on the order's line, beside the name and the number on a wide screen and under them on a
narrower one, with a few words after them that say what the order is promised:

- **ASAP** is how every order starts: ready as soon as the kitchen can, by the quote of its channel
  ("Ready in about 15 min", "There in about 45 min" for a delivery, with the rush and the traffic said as
  before).
- **15 min**, **30 min**, **1 h**: the customer wants it that long from now. The order is for that
  minute, exactly as if the time had been picked by hand: the title and the list say the time, and the
  kitchen's ticket prints ahead of it by the channel's quote ("For 6:45 PM: the ticket prints 15 min
  before"). A time sooner than the quote is said so ("For 6:20 PM: sooner than the 20 min quote") and its
  ticket prints as the order is sent.
- **Later** is for any other time, today or another day. The day (**Today**, **Tomorrow**, **Another
  day**) and the time come out under the buttons. Once the time is picked they fold away again and the
  button itself says them ("7:30 PM", "tomorrow 12:30 PM"); tap it to bring the day and the time back and
  change them.

The lit button is the one that holds. A tap on another changes the order at once, with no Save: **ASAP**
takes a named time off again, a time button counts from the moment it is tapped. An order that is opened
again says its time on the last button, whichever button first named it.

"From now", the rush in the words beside the buttons, "sooner than the quote" and "That time has passed."
all go by the hub's clock, not the tablet's own (`when-something-breaks.md`, "A device whose clock is a
few minutes off"): a tablet that is five minutes off names the same minute for **30 min**, and says the
same words, as one that is right.

Which times are offered is the location's to say: **Location** › **Quote times** › **Time buttons** (a
manager's PIN). Four boxes hold minutes from now, 1 to 1440; an empty box is one button fewer, and all four
empty leave **ASAP** and **Later** alone. They start as 15, 30 and 60. The buttons read "45 min", "1 h",
"1 h 30 min".

- **Once the kitchen has an order for now**, its time stays: the buttons are grey. An order for later that
  was sent ahead keeps its time buttons and **Later**, to move its time; it cannot become ASAP.
- **A catering order** always names its day and time, so it has neither ASAP nor time buttons: one button
  on the line says its day and time ("Pick its day and time" until then) and opens the details, where
  they are picked with the rest of its event.
- **The strip over the line** that says "For 7:30 PM" is still there, with the pack sheet's button. A tap
  on it brings the buttons and the day and the time out (the details, for a delivery or a catering order).

## On a phone

A phone has no room for a row of boxes over the menu, so the line is **one slim row of small type** there:
the name and the number as they stand, or faintly "Name" and "Phone" while they are empty, and the arrow.

- **A tap on the name or on the number** turns the row into the two boxes with the cursor in the one that
  was tapped. When the boxes are left (Enter, or a tap elsewhere) they fold back into the slim row, which
  now says what was typed.
- **When it is for is the third thing the row says**: "ASAP", or the time ("6:45 PM", "Mon 12:30 PM"), or
  "Time?" in red for an order for Later with no time yet. A tap on it brings the buttons out under the
  row, over the top of the menu. A pick puts them back: **ASAP**, a time button, or the time of day picked
  for **Later**. So does a second tap on the word, or a tap anywhere else on the screen.
- **The arrow** opens the rest of the details with the boxes over them and the buttons at their top. A
  touch below them, or on the bar, puts them away and the row is slim again.

(The owner, 29 November 2026: "for mobile displays that don't have a lot of room, have relevant fields be
hidden or just barely readable/visible and expand and editable when clicked on".) A screen 600 points wide
or wider and 480 high or higher, a tablet or a Mac, always shows the boxes.

**A phone held sideways is a phone still** (since 27 December 2026). It is 667 to 956 wide there and 375 to
440 high. By its width it had a tablet's boxes with the buttons and the day under them, some 150 of that
height, and an order for later with an allergy had half a row of the menu left. It has the slim row now, and
what comes out under the row lies over the menu as on an upright phone. The row is as wide there as what it
opens (520), so the arrow stands at the end of it.

## An email address

Under the arrow, the first box is **Email** (the owner, 29 November 2026: "for additional field allow
email"). It is kept on the order as typed, without its spaces. An address that does not look like one
("linda at example") is said so on the box's own upper edge and kept all the same: it never stands between
an order and the kitchen. (The words stood on a line under the box until December 2026. That line came with
the first letter of every address and went with its last, and moved what is under the box both times:
docs/nothing-shifts.md, "Under a box".)

- **A customer who gave an address before has it filled in** with their name when their number is typed or
  their call is answered: the address of their latest order that has one. An address somebody typed stays.
- **An order from the website comes with the address the customer gave there** (the owner, 30 November
  2026: "Online orders should have email so fill out the email field"), kept the same way, and the next
  order taken for their number starts with it ([online-orders.md](online-orders.md)).
- It is on the order and in the check's history ("Email"). **Nothing is emailed**: no receipt, no message.
  It prints on no ticket and no bill.
- The box shows only where the hub keeps the address: an app on a hub that was not updated has no Email
  box, so nothing typed is lost.

## A table

**A server, a bartender or a manager who taps a free table is in its check at once.** The table is theirs
from the tap. Its check counts as many guests as the table has seats (one at a counter seat), or as many as
the party is when it is seated off the waitlist or the reservation book; the count is changed on the check
with **−** and **+**, as before. Where the location turned **Guests and seats** off, the check counts none.

**The seats of a table are nobody's count.** They are what dishes are put on, and the check knows that nobody
has said how many guests sit there. The gratuity for a big party therefore does not go on by itself at a table
for six until somebody has: the check offers it with **Add** in the meantime (`discounts.md`, "A big party's
gratuity"). A tab seated at a free table counts its seats the same way.

One box is left, for the one case somebody has to answer before the check exists: **whose table it is**.

- **A host**, who gives tables out and serves none, taps a free table and picks the server (and the guests,
  where they are counted), as before (`table-servers.md`).
- **A manager who wants to give a free table to somebody else holds it down.** The same box comes up,
  starting on the manager's own name. A plain tap opens the manager's own check.

A table tapped by mistake has an empty check: **Close** on that check frees the table.

## A bar tab

**Tab** opens the tab at once, with **Name on the tab** as a box on the line across the top (24 letters).
The name may stay empty: the tab is then "A tab" in its title and in the list, and its name can be typed
at any time, on the line or by tapping the title.

A tab becomes one as a to-go order does: with its first drink, or when it is left with a name typed.
**Seat at a table** keeps it too, whatever is on it. Seating it at a free table asks nothing of a server, a
bartender or a manager (the check counts the table's seats); a host picks whose table it is.

## Installing

1. `sudo hubctl update` on the hub, first. The hub learns to keep the email address, and the location's
   time buttons.
2. Rebuild the app on every device.

An updated app on a hub that was not updated works as described, without the Email box, and with the
usual three time buttons (15 min, 30 min, 1 h) and no boxes to change them. An old app on an updated hub
still shows its pop-ups and its For later switch.

## For whoever works on the code

- `lib/screens/order_details.dart`: `OrderDetails` wraps the check and the menu of an open to-go order or
  bar tab (`OrderScreen.build`). Its state is public, `OrderDetailsState`: `flush()` writes what was typed
  (the order screen calls it before every operation and as it is left), `unfinished` is what a send still
  misses, `open()` and `editName()` are what the chips and the title of the order screen call,
  `showMissing()` is what a refused send calls and `editWhen()` what the strip that says the time calls.
- **When it is for** is `_when` (the buttons, keys `when:asap`, `when:<minutes>`, `when:later`,
  `when:catering`; the words `takeout-quote`) and `_whenPicker` (the day and the time). They are in the
  line where there is the room, and on a phone in what lies over the screen under it (`build`), brought
  out by `takeout-when-line`. A time button writes what a picked time writes: `for_later: true` and
  `promised_at`. The location's minutes are `Quotes.presets` (`lib/takeout.dart`), `presets` in the hub's
  `quotes` setting (`clean_presets`, `backend/src/pos/orders/quotes.py`); `Quotes.takesPresets` says whether
  the hub keeps them.
- **Put away by a touch elsewhere**: the line and the sheet are `TapRegion`s of one group,
  `OrderDetails.taps`; `_tapAway` is what a touch outside the group does. Anything new on the order screen
  that opens the details joins the group (`TapRegion(groupId: OrderDetails.taps, ...)`, as `_WhenStrip` and
  `_LeavingChip` do), or a tap on it closes them as the finger comes down and opens them again as it comes
  up. `_floatsOverBox` is why the list under an address and Paste are not "elsewhere": they are drawn over
  the whole screen, outside the sheet, in Flutter's own group for text boxes. A new thing that floats over
  the screen for something on the sheet, and is neither a text box's nor a route (a dialog, a menu), has to
  join `OrderDetails.taps` too.
- **The sheet** is `FoldAway` (`lib/screens/fold_away.dart`): give it what lies on it, or null to fold it
  away. While it folds it shows what it last held, takes no touch and holds no cursor, and then it is gone
  from the tree; a test that closes the details waits for that (`pumpAndSettle`) before it says they are
  closed. `FoldArrow` is the arrow that turns. Both are for anything else that folds under a line.
- **A note about the customer** may still be on its way to the hub when the order is left (the tap on
  the back arrow puts the sheet away first, which keeps the note): `_keepNote` remembers where to say that
  it was not kept (`_left`).
- **A new order is a draft**: `OrderScreen(opening: {...})` holds the fields the order would be created
  with and creates nothing. `_appendAll` leads the first batch with `create`; `_left` creates a draft that
  is worth keeping (`_worthKeeping`), and `SeatTab` always does. Whatever starts a to-go order or a tab
  from now on passes `opening:` and never sends `create` itself.
- Details are written through `onFields` (the name, the number, the email, the channel, the language, for
  later) and `onLeaving` (how it leaves, the address, the fee). A name taken off is written as `''`.
- **A new field of an order that the hub must keep goes into `ORDER_FIELDS`** (`backend/src/pos/sync/
  oplog.py`), or the hub drops it. `email` is there; `/settings/quotes` says `"emails": true` so an app
  knows.
- Seating: `_askSeating` in `lib/screens/orders/seating.dart` answers at once for whoever takes tables, and
  shows `_GuestsDialog` (`orders/guests_dialog.dart`) for a host and for a held table (`give: true`).
- **A number of guests nobody said carries `guests_guessed`** beside `guests`: how many of them are a guess
  (`Seating.unasked`, `guestsOp(guessed: …)`, `Fields.guestsGuessed`; `pos/orders/party.py` on the hub). It is
  a number and not a yes or no, because two tables put together may be half counted. A number of guests that
  comes without it was counted, and ends the guess: whatever sets `guests` from now on either knows how many
  there are and says so plainly, or carries the guess along. An app from before this says nothing, and its
  numbers count as counted.
- Tests: `test/details.dart` has what a test needs to drive the details (`newToGo`, `openDetails`,
  `closeDetails`, `pickWhen`, `whenLit`, `leaveOrder`, `ringDish`, `missing`, `written`);
  `test/order_details_test.dart` is the behaviour above, `test/details_fold_test.dart` the touch elsewhere,
  the sheet's coming and going, and the groups.

## Not built

- Sending anything to the email address (a receipt, a ready message).
- A name on a table's check from this line: a table has its guests (`guest-list.md`).
- Putting back, after the details closed, a website's fee that another price replaced.
