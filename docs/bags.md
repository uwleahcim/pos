# Bags: one to-go order that leaves in several

A customer orders for two houses, or for the office and for home. It is one order, with one number, one
total and one payment, and it leaves in bags that go to different places. **Bags** on a to-go order says
which dish goes in which bag, the way a table's dish is rung in on a seat, and a bag can be given a name
("Mom", "Office"). Whoever packs reads the dishes under a bar for each bag.

Since 29 November 2026. Hub and app. Nothing to turn on, and an order nobody puts in bags looks and prints
exactly as before.

The owner, 2026-11-29: "sometimes people want to place an order but want multiple bags since they might go
to different places"; "I wouldn't consider it two separate orders"; "its more like assigning orders to
coursing or people"; "allow optional labeling of bag with like name". And later that day: "When there are
multiple bags, allow splitting checks by bags. Also, for multiple bags print separate tickets for each bag."
Asked whether at the takeout station only or at every station: "Takeout station only", and "Also at any
station the groups items (for us it is just the sushi station)".

## Ringing an order into bags

On a to-go order's bar, between **Allergy** and **Pickup / Delivery**: **Bags**. The bags stand before
Pickup / Delivery so that a phone shows them without scrolling the bar.

1. Tap **Bags**. The order has **Bag 1** and **Bag 2**, each a chip on the bar. What was rung in so far is
   in Bag 1, and Bag 2 is picked; on an order with nothing rung in yet, Bag 1 is picked.
2. Ring the dishes. Each goes in the bag that is picked. Tap another bag's chip to ring into that one, or
   tap that bag's **heading on the check** (Mike, 2026-11-30: "Clicking on the banner for the bag or course
   or seat selects the respective seat"): the two do the same, and both say which bag is picked. The
   heading of the picked bag is filled in the colour of its chip, with a bar down its left edge. A tap on
   the heading that is picked already changes nothing. **Any bag** is no bag to ring into, so its heading
   picks nothing.
3. **+** adds a bag (20 at most). **−** takes the last bag away once nothing is in it.

- **The check lists the dishes under a heading for each bag**, in place of the courses. A bag with nothing
  in it keeps its heading, so a dish can be dragged there.
- **A dish changes bags by dragging it** under another bag's heading: hold the dish, carry it, let go. Sent
  to the kitchen or not, nothing is voided and nothing is cooked again.
- **Dishes in no bag** stand last under **Any bag**: whoever packs puts them where they fit. They come from
  another screen (an online order's dishes before anybody put them in bags, a dish added by a terminal on
  an older app). Drag them into a bag.
- **Back to no bags**: with two bags, **−** makes it one order as it comes again. The dishes stay on the
  order, in no bag, and the names are gone.
- An order that is in bags shows its bags on every screen that opens it, with Bag 1 picked.
- The button is there on a hub that knows of bags (updated to this build or later), on a new order too: from its
  first frame, by what the hub said with the last check (`nothing-shifts.md`, "How a screen opens"). A table's
  check and a bar tab have none: a table's dish is on a seat, and a tab's is in no bag and on no seat.

## Naming a bag

Optional. A bag without a name is its number.

- Tap the **pencil** at the end of a bag's heading on the check, or tap the bag's **chip a second time**
  once it is picked. Type the name, **Save**. **No name** takes it off again. (The rest of the heading
  picks the bag, so the pencil is a button of its own, as tall as the heading and 44 across, clear of the
  bag's name: `docs/how-much-fits.md`, "What a finger needs".)
- One line of at most 20 letters.
- The chip then says `2 · Office`, the heading `Bag 2 · Office`, and the papers `BAG 2  OFFICE`.

## It stays one order

One number, one total, one payment, one customer, one ready text, one delivery, one row on the pickup
board and on the delivery screens. The delivery fee, the address, the guest's number and their points, an
online order's paid state and Shipday are the order's, as before: none of them knows of bags.

### Each bag paid apart

A customer who wants each bag paid apart is a split of the check (`split.md`), and it is still one order.
**Split** on an order in bags has **By bag**: one tap, and every bag with a dish in it has a check of its
own.

- **A bag's check is called by its bag**, on the Split screen, on its bill and on the bill's entry in the
  print log: `Bag 2 · Office` on the screen, `Order #42  Bag 2 (Office)` on the bill, which says under it
  "One of 2 checks, one for each bag".
- A dish in no bag is shared by every check in equal parts. A dish rung into a bag later goes to that bag's
  check by itself.
- A check somebody makes by hand beside the bags' (**New check** on the Split screen) is a number like any
  other: "Check 3".
- **Pay** asks which bag pays and takes the money for that one; the Split screen has a Pay beside each
  (`split.md`, "Paying"). The order closes as it is handed over, as before.
- Each bag's own ticket then says what its own check owes (see "On paper").
- **One check** on the Split screen puts everything back together. The bags stay as they are.

## On paper

- **The takeout station prints a ticket for each bag**, so each ticket can go with its bag. A ticket is
  headed with its bag's bar, as big as a dish and white on black (`BAG 1  MOM`, `BAG 2  OFFICE`), lists
  that bag's dishes alone, and says under the bar which of them it is: "Ticket 2 of 3, one for each bag".
  See "A ticket for each bag" below.
- **The cooks' tickets** stay one a station, keep their dishes as they come and mark the bag after a dish:
  `1 x Lo Mein [BAG 2]`. A cook makes it the same whichever bag it leaves in.
- **A station that packs dishes together itself** (a sushi bar fills its own trays) prints a ticket for each
  bag too, once the location says it is one. See "Stations that pack by bag" below.
- **The pack sheet** (`catering.md`) lists its dishes by bag too, and counts them: "7 dishes to pack in 3
  bags".
- **The labels** (`bag-labels.md`): asked for by the number of bags the dishes were rung into, each label
  says what its bag is called under `BAG 2 OF 3`. The box points at that number. Asked for by another
  number the labels are numbered and no more, since a bag that took two has no one label.
- **A station's screen** (`kitchen-screens.md`) says `Bag 2 · Office` beside a dish, where a table's dish
  says its seat.
- **The check's history** (`check-history.md`) says the bag a dish was rung into, each move from one bag
  to another, and each name given, changed or taken off.

### A ticket for each bag

The takeout station's copy of a to-go order is the one the bags are packed from (`printing.md`, "Which
dish goes in which bag"). For an order in several bags it comes out as one ticket a bag, lowest bag first.

- **Every one of them says whose it is**: the order's number and name, when it is due, the allergies, and
  `ALSO IN THE BAG` with what the customer wanted besides the food. Whichever ticket a packer holds says
  all of it.
- **The dishes in no bag** come out last on a ticket of their own headed `ANY BAG`: whoever packs puts
  them where they fit.
- **The money.** An order paid as one says the order's money on every ticket. While something is owed the
  line under it says so: `NOT PAID  $68.37`, then "for the whole order", so three tickets are not read as
  three sums. An order paid a check a bag (**By bag**, above) says each bag's own check on its ticket:
  `PAID`, or `NOT PAID  $34.24` with "for this bag's check". The `ANY BAG` ticket says nothing of the money
  then, since its dishes are shared by the checks.
- **What is sent with dishes of one bag alone prints one ticket**, as before: a dish added to Bag 2 later
  prints one ticket headed `BAG 2  OFFICE`. A void prints at the takeout station for each bag it touches.
- **Each is a paper of its own in the print log** (`printing.md`, "The print log"): "#42 Linda, bag 2
  (Office)", "#42 Linda, any bag". Each can be reprinted by itself.
- **One paper for the whole order** stays one paper: the notice of an allergy told late and the
  `*** BAGS CHANGED ***` slip list the order by bag under bars, and the pack sheet does too.
- A location with **no takeout station** prints none of this at a packing counter: the cooks' tickets mark
  the bag and no more, but for the stations below.
- An order in one bag, or in none, prints the takeout station's one ticket as before.

### Stations that pack by bag

A wok cook hands over one box a dish, and the takeout counter sorts the boxes into bags. A sushi bar puts
several rolls in one tray, so it is the sushi bar that must know which rolls go in which bag. A station
like that prints a ticket for each bag too.

**Location settings › Printers**, on the **To-go orders** card under the takeout station: **A ticket for
each bag**, with a chip for each station. Tap the stations that pack several dishes together (a picked
one is lit), **Save**. None is picked to start with. The takeout station has no chip: it prints a ticket for each bag anyway.

- **Its tickets of a to-go order in bags** list its own dishes under a bar for each bag, in place of the
  mark after a dish. Dishes of several bags come out as a ticket a bag, each with "Ticket 1 of 2, one for
  each bag" under the bar; its dishes in no bag on one headed `ANY BAG`; dishes of one bag alone on one
  ticket.
- **It is still a cook's ticket**: its own dishes and no others, naming the other stations like any cook's
  ("Also at: Wok 1"), and it says nothing of the money or of what else goes in the bag. Those are said
  where the bag is handed over. Cut by bag, it leaves off the count of stations cooking ("Ticket 2 of 3"):
  the line under the bar counts its bags, and two counts on one paper would be read as one.
- **Bags changed after the order was sent**: the station gets the `*** BAGS CHANGED ***` slip too, with its
  own dishes by bag, when one of the dishes that changed is its own. A wok dish that changes bags tells the
  takeout station alone.
- **A ticket it shares with other stations** (one printer set to one ticket for all, or a group) is cut by
  bag as soon as one of its dishes is on it, the other stations' dishes with it.
- A table's order prints there as it always did: a dish is on a seat. So does a to-go order in no bags.
- Each ticket is a paper of its own in the print log, as the takeout station's are.

### Bags changed after the order was sent

The bags are being packed from a ticket that says otherwise. So the **takeout station** gets a slip
headed `*** BAGS CHANGED ***` with the whole order by bag as it stands: "Pack the bags by this list". The
cooks get nothing, no dish is marked changed, and nothing is cooked twice. (A station that packs by bag
itself gets one for its own dishes: see above.)

- The slip waits until the bags have stood still for **15 seconds**, so moving five dishes prints one slip,
  not five.
- Bags put back as they were before it prints: no slip.
- A dish that was not sent yet changes bags quietly: its own ticket will say its bag.
- An order that was picked up, went out with its driver or was voided in the meantime gets none.
- A name given to a bag that holds nothing the kitchen has: no slip.
- A location with no takeout station gets no slip: nobody packs from a ticket there.
- The slips that wait are kept in the hub's memory. A hub restarted in those 15 seconds prints none; the
  pack sheet (**Pack sheet** on the order) says the bags as they stand any time.

## Limits

- 20 bags an order, the same as the checks a table splits into.
- An allergy is noted for the whole to-go order, not for one bag.
- A label does not list the dishes of its bag.
- The website's customers cannot ask for bags: an online order arrives in none, and somebody at the POS puts
  its dishes in bags.
- A bag opened with **+** that holds no dish and has no name is known to the screen that opened it alone,
  until a dish goes in.

## How it is kept

A to-go order has no seats, so a line's `seat` is its bag there: `seat: 2` is Bag 2 (`pos.orders.bags`).
What a bag is called is the order field `bag_names`, `{"1": "Mom", "2": "Office"}`, for the bags that were
given a name; the hub tidies it and refuses names it cannot read (`invalid_bag_names`). No new operation:
a dish changes bags with `set_line`, and for a to-go order that is not one of the changes that mark a sent
dish changed. `GET /orders/{id}/check` says `"bags": true` on a hub that knows of them, which is what shows
the button.

A ticket for each bag is cut where the tickets are made (`PrintService.send`): `bag_tickets` in
`pos.printing.ticket` makes one `Ticket` a bag out of the takeout station's (`Ticket.one_bag`), each queued
as a job of its own, `<the ticket's job id>:bag<N>` (`:bag0` for the dishes in no bag), so a ticket sent
twice still prints once. `bag_money` says what each says of the money. The stations that pack by bag are
`bag_stations` of the printers setting (`GET`/`PUT /settings/printers`, a list of station codes; a call
without it keeps what is saved), read by `PrintService.packs_by_bag`; the app's chips are on
`_takeoutCard` in `lib/screens/printers/view.dart` and show only when the hub answers the list. A check a bag is the hub's split
"by seat" (`pos.orders.split`), nothing new; `bill_for` and the Split screen only call such a check by its
bag.
