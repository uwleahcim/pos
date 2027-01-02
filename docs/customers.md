# Customers remembered by their phone number

Linda calls. Since 2026-11-15 the to-go form that opens for her call already says who she is: her name,
how often she has ordered, the line the restaurant keeps about her ("no MSG, side door"), and her latest
orders, each with a **Same again** button. It is the first slice of the customer records the architecture
plans for later, pulled forward because the phones are built in.

**What it is not.** Nothing about a customer is typed in for its own sake: no customer list to keep up, no
form to fill. (The customers the restaurant had before this POS can be loaded once, from a sheet, at the
hub's terminal: `customer-list.md`. They then show here like anybody, and in the guest list, with nothing
to keep up. And since 3 December 2026 a manager can put a guest's name, e-mail and address right in the
guest list, or add a guest there: `guest-list.md`, "A guest's name, e-mail and address". Nothing has to
be.) There are no saved addresses (nothing delivers yet), no points, no messages to customers, and
the phone system is untouched: the caller's name on the ringing strip is still the phone company's (the
tags a manager put on the caller show under it, since 23 November 2026: "Who sees it"). A customer is a
phone number that has ordered; a walk-in who gives no number is nobody to remember.

## On the to-go form

Since 29 November 2026 "the form" is the order itself (`order-details.md`): a to-go order opens with
nothing asked, the name and the number are boxes on a line across its top, and what is described here
shows under the arrow at the end of that line. Where this guide says **Start**, the order is simply there:
its first dish, or leaving it with a name or a number typed, is what keeps it.

The form looks the number up when it opens for a caller, and whenever a number of seven digits or more is
typed into it (it waits for the typing to pause). Numbers match by their digits: `+1 (781) 555-1234` and
`781 555 1234` are the same customer. Under the phone box:

- **The name** from their latest order that has one fills the name box, unless a name was typed there.
  It replaces the phone company's caller-ID name ("WIRELESS CALLER"), which is rarely the person.
  Where a manager typed the guest's name in the guest list, that name stands, whatever the orders say
  (`guest-list.md`, "A guest's name, e-mail and address"). The same goes for their e-mail and their
  address.
- **One line on how well the restaurant knows them**: `12 orders since Mar 2025, the last on Nov 3`, or
  `No orders from this number yet`. A voided order does not count; one opened and left empty does.
  A table's check or a bar tab with their number typed on it counts too (`guest-list.md`, "A walk-in's
  number"), though a call from that number never opens it: a table's check is not a caller's order.
  For a customer of the list from before this POS the orders they placed before are counted in, and
  said: `40 orders since Mar 2012, the last on Nov 3, 38 of them before this POS` (`customer-list.md`).
- **Their tags**, each a small label ("VIP", "Catering client"), when a manager has put some on them in the
  guest list (`guest-list.md`, "Tags and the note"). Since 2026-11-23. They are read here and not changed:
  a tag is put on and taken off in the guest list.
- **Note about this customer**: one line, 120 characters. It is saved when its box is left or the order is,
  and the tick in the box saves it at once, so a note can be written or corrected without starting an order
  (type the number, write the note, tick, go back). An empty note takes it off. The hub keeps who wrote it and when.
- **Their latest five orders that had dishes on them**, newest first: the day, what it came to, the dishes,
  and **Same again**.
- **Where their last delivery went.** When the order is a delivery, the address of the latest order that
  was brought to them is already in the address box, with what was said for the driver then
  (`delivery.md`). It is read off that order, like the name: no address book is kept. An address a
  manager typed for the guest in the guest list is offered in its place; what was said for the driver
  comes along only where it was said of that same address.

Picking up a call still opens the order the number placed earlier **today** when there is one (a customer
calling back about their order lands on it); the form with the customer on it opens when there is none.

When the call is about a table, the form has **Book a table** at its top right, and lists the tables the
number has booked already (docs/reservations.md, "When somebody calls").

## A list of numbers while typing

Since 5 December 2026 (Mike: "when entering guest phone number, it should auto complete based on numbers in
the system and show a list of matching numbers along with guest name"). Under every box a guest's phone
number is typed in, the numbers the restaurant knows that the digits so far could become drop down, each
with the guest's name:

    781 555 0142  Linda Chen
    781 555 0187  Wei Zhang
    781 555 0199

- **A tap on a line** puts that number in the box, whole, written `781 555 0142`, and the guest's name in
  the form's name box. On a to-go order the customer is then looked up at once, as for a number typed to
  its end: the note, the tags, the past orders and where the last delivery went.
- **A number typed to its end** fills the name the same way, without a tap. The to-go order and a walk-in's
  number always did; the waitlist, a reservation and a new text do now.
- **A name somebody typed stays.** Whoever is at the screen heard it from the guest a moment ago; the hub's
  name goes only into a name box that is empty, or that still holds a name an earlier number put there.
  The line that was tapped said the hub's name, so nothing is hidden.
- **Where.** The phone box of a to-go or delivery order; a walk-in's number at a table or on a bar tab
  (`guest-list.md`, "A walk-in's number"); **Add** on the waitlist; a reservation; **New text**. Not
  **Add a guest** in the guest list, which is for somebody the list does not have, and not the boxes that
  hold a number of the restaurant's own or of the staff.

**What is listed.** Nothing until three digits are typed: fewer could be anybody. Then at most six lines,
in this order: the number itself when the restaurant knows it; the numbers that begin with the digits
typed; and the ten-digit numbers that go on that way after their area code, so `555 01` finds
`781 555 0142` (up to seven digits typed: more than that has an area code in it). A `1` typed in front is
the country's and is looked past. Within each of the three, whoever the restaurant heard from last comes
first: their latest order here, their last day on the list from before this POS, or the day a manager last
typed something about them.

**Who the restaurant knows** is the guest list (`guest-list.md`): every number with an order here that was
not voided, the customers from before this POS (`customer-list.md`), the guests a manager added or typed
something about, and the numbers that carry a tag. **The name** on a line is exactly the name the
customer's card says for that number ("On the to-go form" above), by the same rule: what a manager typed,
else the name on their latest order that has one, else the list's from before. A number nobody is named
for is listed alone. (Since this list, a number known only by the name it was tagged under, a reservation's
say, is called by that name on its card too.)

**Nothing moves.** The list lies over whatever is under the box, as the list of addresses under a street
does (`delivery.md`, "A list of addresses while typing"): the same card, the same lines, the same keys. The
hub is asked once the typing pauses; a list that would only repeat the number in the box is not shown; the
list goes when the box is left or something else is touched. With a keyboard the arrow down goes into the
list, Enter takes a line and Escape puts the list away.

**Who sees it.** Only a screen somebody is signed in at: the call is answered to a sign-in's token and to
nothing else (`security.md`). Looking one whole number up was always open to the restaurant's network, but
a list by the first digits would hand anybody there the guest list a few lines at a time.

**When there is no list** (no hub answering, a hub older than this, nobody signed in) the box is the box it
was, and a number typed to its end on a to-go order still looks the customer up.

## Same again

A tap starts the new order as **Start** would (the name, the channel, the language and the time as the form
has them) and puts the past order's dishes on it: each with the choices it had (brown rice, extra spicy),
its quantity and its note ("extra crispy"), on the course a dish rung in by hand would go to. Then the
screen says, while the customer is still on the call:

- `Same again: 3 dishes added.`
- **A price that is not what it was**: `General Tso's Chicken (Qt) is $13.95 now, was $12.95.` Dishes are
  always sold at today's menu, never at the old price.
- **A dish that was left off, and why**: `NOT added: California roll. It is sold out today.` The reasons:
  it is sold out today, it is no longer on the menu, one of its choices is sold out or no longer offered,
  its choices have changed since, or it was typed in by hand and never came from the menu.
  Ring it in by hand or tell the customer.

Nothing is sent to the kitchen by Same again: the dishes are on the check like any others, to change, take
off, pay and send. A dish that was voided on the past order is not had again.

The drinks a table or a tab had a while ago are had again on its own check, with **Same round again**
(`round-again.md`).

## On the order

A to-go order whose number has a note shows it in a slim strip under the app bar, `Customer note: no MSG,
side door`, for whoever rings the dishes in, on a new order and on one a caller comes back to. The note is
for the person taking the order. **It does not print in the kitchen**: what the kitchen must know goes on
the dish, as always.

The customer's tags stand in the same strip, before the note, as small labels: `VIP` `Catering client`
`Customer note: no MSG, side door`. A customer with tags and no note has a strip with the labels alone.
Where it all fits it is one line; on a narrow phone the note goes under the labels, so neither hides the
other. Any order that carries a phone number shows them, as it shows the note. The tags print nowhere
either, on no kitchen ticket and no bill.

The check of a table has the strip too when the host seated its party from a reservation or the waitlist:
the party's name, the tags that guest carries and the note of the reservation or the party, with no number,
and nothing is written onto the check for it (`guest-list.md`, "At the table"). That note is the
reservation's, not the customer note of this page: the customer note shows only on an order with their
number. The floor map says that party's name on the table, with a star for a guest who carries a tag
(`guest-list.md`, "On the floor map").

## Who sees it

Anyone signed in at a terminal sees the customer and may write the note, as anyone may take the order. A
customer's name and number were already on every order they placed; the note is the one new thing kept
about them, so keep it to what serves the order.

Anyone who takes the call or the order sees the customer's tags too, and nobody changes them there. The
tags are put on by a manager in the guest list, so **a tag is something the whole staff may read**: "VIP"
and "Catering client", not an opinion of a guest.

**While the call still rings** the strip at the top of the screen shows the caller's tags, on every screen
where somebody is signed in, so whoever picks up knows who it is first. The hub is asked for them as the
phone rings, so they come a moment after the strip: as its last line, under the number and the buttons, and
**Answer** stays where it was. Nothing else about the customer is on the strip: the name the restaurant
knows, the note and the past orders come with the to-go form once the call is answered. The sign-in pad and
a locked screen show the number alone, and so does a screen whose hub is not answering or is older than
this. The same tags show on the customer's reservation and on their line of the waitlist (`guest-list.md`,
"Where the tags show").

All the customers on one screen, with their visits, what they spent and their favourite dishes, are for a
manager: Location › **Guests** (`guest-list.md`). A manager can write the note there too, and put tags on
a guest ("VIP").

## When a hub is not answering

With no hub answering, or on a hub older than this, the form is what it was before: name, phone, channel,
time. The customer, the note and Same again need a hub, since the past orders are there.

## How it is kept

- **Nothing is copied.** The name, the count, the dates and the past orders are read from the order log
  each time. The orders index (`orders` in PostgreSQL, kept in step with the log in the same transaction)
  now keeps each order's phone number as digits, so a number's orders are found however old they are
  without replaying the log. A hub updated from before this works the column out for every order once, at
  start.
- **The note** is the one thing stored: `customer_note` (the number's digits, the note, who wrote it and
  when), in the hub's database like location settings, so the second hub has it too. A standby hub answers
  503 `read_only` to a save and the terminal moves on to the hub in charge.
- What the calls answer is written down as types (`backend/src/pos/api/answers/customers.py`:
  `CustomerCard`, `NumbersMatched`, `CustomerNote`, `CustomerTags`, `SameAgain`, `OrderCalls`), and every
  test that reads one holds it to them (`answers.md`). A screen nobody is signed in on gets the greeting
  only, so all of a card but `phone`, `known`, `name` and `tags` is declared as not always there.
- `GET /customers/lookup?phone=` answers `known`, `name`, `note`, `tags`, `orders`, `first_ms`, `last_ms`
  and `recent` (each with `order_id`, `opened_ms`, `order_no`, `status`, `channel`, `total`, `items`)
  to a screen somebody is signed in on (the sign-in's token, `docs/security.md`, "Who may read what"); to
  one nobody is, `phone`, `known`, `name` and `tags` alone.
  `known` is false for a number with no order, no note and no tag, and for one of fewer than seven digits.
  `tags` is the words alone, read from the guest list's store (`pos/guest_tags.py`); who put them on is
  the guest list's to say. Nothing on this call or on `PUT /customers/{phone}` writes a tag.
  For a number on the list of the customers from before this POS (`customer-list.md`) it answers `before`
  as well (`orders`, `first_ms`, `last_ms`: what the list counts, apart from the orders taken here),
  `known` is true, and `name`, `email` and `address` are the list's where no order here has one. `before`
  is null for every other number.
  What a manager typed of the three in the guest list stands over both (`pos/guest_details.py`, `stands`;
  `customer_card(..., details=)`), an emptied one is said only by an order opened since, and a number with
  something typed that stands is `known`.
- `PUT /customers/{phone}` with `note` and `by` keeps the note (on one line, cut to 120 characters).
- `POST /customers/match` with `typed` (what is in the box; the digits are taken from it, and they travel
  in the body, not in the address) answers `typed` (the digits), `from` (3), `most` (6) and `matches`, each
  a `phone` (digits) and a `name` ('' where there is none). 401 `signed_out` without a sign-in's token.
  Nothing is stored for it: the hub keeps the guest list's numbers in memory, each with when the restaurant
  last heard from it, and reads them again when they are more than 30 seconds old (`pos/phone_list.py`,
  `PhoneBook`; a few ms to match; what it reads of the orders is under "What the two lists read of the
  orders" below). The
  names are read at each asking, for the six lines only (`name_of` in `pos/customers.py`, held to
  `customer_card` by a test), so a name put right a second ago is the name listed. A list that cannot be
  read is an empty list, never an error: it is a help.
- `GET /orders/{id}/again` answers `lines` (each with `item`, `qty`, `note`, `request`, `unit_price`, `was`)
  and `missing` (each with `item`, `qty`, `why`). It adds nothing: the terminal appends an `add_line` for
  each line, and the hub prices each one again as it does every dish.

### What the two lists read of the orders

The list of numbers and the list of addresses (`delivery.md`) are both built from the orders that carry a
customer's number, and both are read again while somebody is typing: the numbers every half minute, the
addresses every minute, in the request of whoever typed. Until the audit of 2026-12-24 each reading fetched
every order with a number ever taken and sorted them out in the hub. That grew by the day: on two made-up
years (182,500 orders, 82,125 with a number) the numbers took about 0.3 s and the addresses about 0.35 s of
the hub's own work, and while the hub does that work every other screen waits its turn.

The rule since then: **a list while typing never asks the store for every order.**

- The list of numbers asks `store.numbers()`: one line for each number (`Carries`: the number, how many
  orders carry it, when the newest was opened). PostgreSQL counts them itself (`_NUMBERS` in
  `pos/sync/pgstore.py`); the store in memory counts by the same rule written once in Python (`numbers_of`
  in `pos/sync/oplog.py`). A voided order says nothing of its number, and neither does an order nothing
  was ever written on. Whether a number can be a guest's (seven to fifteen digits) stays the book's to say.
- The list of addresses asks `store.with_phone(since_ms=)` for the orders of its own 400 days. The
  database makes the cut, so what the book reads stops growing once the restaurant is 400 days old.
- `store.with_phone()` with no moment still hands over every order with a number. The guest list
  (`/reports/guests`) reads that, once for each time a manager opens it; nothing that is typed into does.

Somebody who adds a list or changes one of these keeps three things:

1. A screen is told what it was told before. `backend/tests/test_lookup_reads.py` builds each answer the
   old way (written out in the test, from every order with a number) and the new way on the same orders,
   while orders change, are voided and lose their number, and holds the two equal.
2. The two stores agree. The same test runs on the store in memory and on PostgreSQL, and one test holds
   the two side by side at every step. A new way to ask the store is written for both.
3. No new table and no new column was needed, and no index: both questions are answered from the `orders`
   table as migration 1 made it.

What is still to do, and why it was left: the list of addresses still walks every order of its 400 days
once a minute (about 45,000 of them at this size), to see which were brought somewhere. Asking only for the
orders that changed since the last look would end that. `orders.version` says which those are, and reading
by it takes an index the table does not have (`orders (version)`), so it waits for a migration.

Code: `backend/src/pos/customers.py`, the phone column in `pos/sync/oplog.py` and `pos/sync/pgstore.py`, the
endpoints in `pos/api/customers.py`, the list of numbers in `pos/phone_list.py`;
`apps/pos_app/lib/customers.dart`, the form in `screens/order_details.dart`, the strip in
`screens/order/customer_strip.dart`, a tag's label in `screens/guest_tag_mark.dart`, the list of numbers in
`lib/phone_list.dart` and `screens/phone_box.dart` (`PhoneBox`, on the `DropsList` the address box uses).
Tests: `backend/tests/orders/test_customers.py`, `backend/tests/orders/test_guest_tags.py` (the tags on the
card), `backend/tests/test_orders_index.py`, `backend/tests/orders/test_phone_list.py`,
`backend/tests/test_lookup_reads.py` (what the two lists read),
`apps/pos_app/test/customers_test.dart`, `apps/pos_app/test/phone_list_test.dart`.
