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
- **One line on how well the restaurant knows them**: `12 orders since Mar 2025, the last on 3 Nov`, or
  `No orders from this number yet`. A voided order does not count; one opened and left empty does.
  A table's check or a bar tab with their number typed on it counts too (`guest-list.md`, "A walk-in's
  number"), though a call from that number never opens it: a table's check is not a caller's order.
  For a customer of the list from before this POS the orders they placed before are counted in, and
  said: `40 orders since Mar 2012, the last on 3 Nov, 38 of them before this POS` (`customer-list.md`).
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

## Same again

A tap starts the new order as **Start** would (the name, the channel, the language and the time as the form
has them) and puts the past order's dishes on it: each with the choices it had (brown rice, extra spicy),
its quantity and its note ("extra crispy"), on the course a dish rung in by hand would go to. Then the
screen says, while the customer is still on the call:

- `Same again: 3 dishes added.`
- **A price that is not what it was**: `General Tso's Chicken (Qt) is $13.95 now, was $12.95.` Dishes are
  always sold at today's menu, never at the old price.
- **A dish that was left off, and why**: `NOT added: California roll. It is sold out today.` The reasons:
  it is sold out or off the menu today, it is no longer on the menu, one of its choices is sold out or no
  longer offered, its choices have changed since, or it was typed in by hand and never came from the menu.
  Ring it in by hand or tell the customer.

Nothing is sent to the kitchen by Same again: the dishes are on the check like any others, to change, take
off, pay and send. A dish that was voided on the past order is not had again.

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

**While the call still rings** the strip at the top of the screen shows the caller's tags under the number
and the phone company's name, on every screen where somebody is signed in, so whoever picks up knows who
it is first. Nothing else about the customer is on the strip: the name the restaurant knows, the note and
the past orders come with the to-go form once the call is answered. The sign-in pad and a locked screen
show the number alone, and so does a screen whose hub is not answering or is older than this. The same
tags show on the customer's reservation and on their line of the waitlist (`guest-list.md`, "Where the
tags show").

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
- `GET /customers/lookup?phone=` answers `known`, `name`, `note`, `tags`, `orders`, `first_ms`, `last_ms`
  and `recent` (each with `order_id`, `opened_ms`, `order_no`, `status`, `channel`, `total`, `items`).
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
- `GET /orders/{id}/again` answers `lines` (each with `item`, `qty`, `note`, `request`, `unit_price`, `was`)
  and `missing` (each with `item`, `qty`, `why`). It adds nothing: the terminal appends an `add_line` for
  each line, and the hub prices each one again as it does every dish.

Code: `backend/src/pos/customers.py`, the phone column in `pos/sync/oplog.py` and `pos/sync/pgstore.py`, the
three endpoints in `pos/api/customers.py`; `apps/pos_app/lib/customers.dart`, the form in
`screens/orders_screen.dart`, the strip in `screens/order/customer_strip.dart`, a tag's label in
`screens/guest_tag_mark.dart`. Tests: `backend/tests/orders/test_customers.py`,
`backend/tests/orders/test_guest_tags.py` (the tags on the card), `backend/tests/test_orders_index.py`,
`apps/pos_app/test/customers_test.dart`.
