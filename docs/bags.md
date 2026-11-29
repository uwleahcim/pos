# Bags: one to-go order that leaves in several

A customer orders for two houses, or for the office and for home. It is one order, with one number, one
total and one payment, and it leaves in bags that go to different places. **Bags** on a to-go order says
which dish goes in which bag, the way a table's dish is rung in on a seat, and a bag can be given a name
("Mom", "Office"). Whoever packs reads the dishes under a bar for each bag.

Since 29 November 2026. Hub and app. Nothing to turn on, and an order nobody puts in bags looks and prints
exactly as before.

The owner, 2026-11-29: "sometimes people want to place an order but want multiple bags since they might go
to different places"; "I wouldn't consider it two separate orders"; "its more like assigning orders to
coursing or people"; "allow optional labeling of bag with like name".

## Ringing an order into bags

On a to-go order's bar, between **Allergy** and **Pickup / Delivery**: **Bags**. The bags stand before
Pickup / Delivery so that a phone shows them without scrolling the bar.

1. Tap **Bags**. The order has **Bag 1** and **Bag 2**, each a chip on the bar. What was rung in so far is
   in Bag 1, and Bag 2 is picked; on an order with nothing rung in yet, Bag 1 is picked.
2. Ring the dishes. Each goes in the bag that is picked. Tap another bag's chip to ring into that one.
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
- The button is there on a hub that knows of bags (updated to this build or later). A table's check and a
  bar tab have none: a dish there is on a seat.

## Naming a bag

Optional. A bag without a name is its number.

- Tap a bag's **heading on the check** (the pencil beside "Bag 2"), or tap the bag's **chip a second time**
  once it is picked. Type the name, **Save**. **No name** takes it off again.
- One line of at most 20 letters.
- The chip then says `2 · Office`, the heading `Bag 2 · Office`, and the papers `BAG 2  OFFICE`.

## It stays one order

One number, one total, one payment, one customer, one ready text, one delivery, one row on the pickup
board and on the delivery screens. The delivery fee, the address, the guest's number and their points, an
online order's paid state and Shipday are the order's, as before: none of them knows of bags.

A customer who wants **each bag paid apart** is a split of the check, which is something else
(`split.md`): on the Split screen an order in bags has **By bag**, a check for each bag in one tap.

## On paper

- **The takeout station's ticket** lists the dishes under a bar for each bag, as big as a dish and white on
  black: `BAG 1  MOM`, `BAG 2  OFFICE`, and `ANY BAG` over the dishes in none.
- **The cooks' tickets** keep their dishes as they come and mark the bag after a dish: `1 x Lo Mein [BAG 2]`.
  A cook makes it the same whichever bag it leaves in.
- **The pack sheet** (`catering.md`) lists its dishes by bag too, and counts them: "7 dishes to pack in 3
  bags".
- **The labels** (`bag-labels.md`): asked for by the number of bags the dishes were rung into, each label
  says what its bag is called under `BAG 2 OF 3`. The box points at that number. Asked for by another
  number the labels are numbered and no more, since a bag that took two has no one label.
- **A station's screen** (`kitchen-screens.md`) says `Bag 2 · Office` beside a dish, where a table's dish
  says its seat.
- **The check's history** (`check-history.md`) says the bag a dish was rung into, each move from one bag
  to another, and each name given, changed or taken off.

### Bags changed after the order was sent

The bags are being packed from a ticket that says otherwise. So the **takeout station alone** gets a slip
headed `*** BAGS CHANGED ***` with the whole order by bag as it stands: "Pack the bags by this list". The
cooks get nothing, no dish is marked changed, and nothing is cooked twice.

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
