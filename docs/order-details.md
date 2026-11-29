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
- **The arrow** at the end of the line opens the rest of the details, and closes them again. They lie over
  the top of the check and the menu while they are open, and nothing else on the screen is blocked: a dish
  can still be tapped beside them.

Under the arrow is everything the old form asked, and it works as it did there:

- **Email** (see "An email address" below).
- What the restaurant knows of the number: the customer's name, how often they ordered, their tags, the
  note about them, their latest orders with **Same again**, and the tables they have booked
  (`customers.md`, `reservations.md`).
- **Counter**, **Phone** or **Catering**, the language of the texts, and **Book a table** while the order
  is by phone.
- **Pickup** or **Delivery**, with the address, the note for the driver and the delivery fee
  (`delivery.md`).
- **For later**, with the day and the time; a catering order's guests and its note (`catering.md`).

**Nothing has a Save button.** A box is kept when it is left, when Enter is pressed in it, when the details
are closed, and when the order is left or sent. A chip (the channel, Pickup or Delivery, a delivery fee)
is kept at the tap. Whatever was typed and not kept yet is written before the next dish goes on the order,
so the kitchen never has a dish ahead of the name that was typed before it.

One fee waits for the details to close: on an order that carries a fee no button can put back (the one the
website charged, or a price the list no longer has), a tap on another price is kept when the details
close, and a tap on the order's own fee before that takes it back.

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
- An order **for later**, or a catering order, with no time: "Pick the time it is for." A time that has
  passed on an order the hub already keeps for later says "That time has passed."

Dishes can be rung in all the while. An order that came in from the website is sent as it came.

## On a phone

A phone has no room for a row of boxes over the menu, so the line is **one slim row of small type** there:
the name and the number as they stand, or faintly "Name" and "Phone" while they are empty, and the arrow.

- **A tap on the name or on the number** turns the row into the two boxes with the cursor in the one that
  was tapped. When the boxes are left (Enter, or a tap elsewhere) they fold back into the slim row, which
  now says what was typed.
- **The arrow** opens the rest of the details with the boxes over them.

(The owner, 29 November 2026: "for mobile displays that don't have a lot of room, have relevant fields be
hidden or just barely readable/visible and expand and editable when clicked on".) A screen 600 points wide
or wider, a tablet or a Mac, always shows the boxes.

## An email address

Under the arrow, the first box is **Email** (the owner, 29 November 2026: "for additional field allow
email"). It is kept on the order as typed, without its spaces. An address that does not look like one
("linda at example") is said so under the box and kept all the same: it never stands between an order and
the kitchen.

- **A customer who gave an address before has it filled in** with their name when their number is typed or
  their call is answered: the address of their latest order that has one. An address somebody typed stays.
- It is on the order and in the check's history ("Email"). **Nothing is emailed**: no receipt, no message.
  It prints on no ticket and no bill.
- The box shows only where the hub keeps the address: an app on a hub that was not updated has no Email
  box, so nothing typed is lost.

## A table

**A server, a bartender or a manager who taps a free table is in its check at once.** The table is theirs
from the tap. Its check counts as many guests as the table has seats (one at a counter seat), or as many as
the party is when it is seated off the waitlist or the reservation book; the count is changed on the check
with **−** and **+**, as before. Where the location turned **Guests and seats** off, the check counts none.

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

1. `sudo hubctl update` on the hub, first. The hub learns to keep the email address.
2. Rebuild the app on every device.

An updated app on a hub that was not updated works as described, without the Email box. An old app on an
updated hub still shows its pop-ups.

## For whoever works on the code

- `lib/screens/order_details.dart`: `OrderDetails` wraps the check and the menu of an open to-go order or
  bar tab (`OrderScreen.build`). Its state is public, `OrderDetailsState`: `flush()` writes what was typed
  (the order screen calls it before every operation and as it is left), `unfinished` is what a send still
  misses, `open()` and `editName()` are what the chips and the title of the order screen call.
- **A new order is a draft**: `OrderScreen(opening: {...})` holds the fields the order would be created
  with and creates nothing. `_appendAll` leads the first batch with `create`; `_left` creates a draft that
  is worth keeping (`_worthKeeping`), and `SeatTab` always does. Whatever starts a to-go order or a tab
  from now on passes `opening:` and never sends `create` itself.
- Details are written through `onFields` (the name, the number, the email, the channel, the language, for
  later) and `onLeaving` (how it leaves, the address, the fee). A name taken off is written as `''`.
- **A new field of an order that the hub must keep goes into `ORDER_FIELDS`** (`backend/src/pos/sync/
  oplog.py`), or the hub drops it. `email` is there; `/settings/quotes` says `"emails": true` so an app
  knows.
- Seating: `_askSeating` in `lib/screens/orders_screen.dart` answers at once for whoever takes tables, and
  shows `_GuestsDialog` for a host and for a held table (`give: true`).
- Tests: `test/details.dart` has what a test needs to drive the details (`newToGo`, `openDetails`,
  `closeDetails`, `leaveOrder`, `ringDish`, `missing`, `written`); `test/order_details_test.dart` is the
  behaviour above.

## Not built

- Sending anything to the email address (a receipt, a ready message).
- A name on a table's check from this line: a table has its guests (`guest-list.md`).
- Putting back, after the details closed, a website's fee that another price replaced.
