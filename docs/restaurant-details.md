# The restaurant's own details

What the restaurant says of itself on its papers: its **name**, **address**, **phone** and **fax** numbers,
**email** address, **website** and **hours**. A manager types them once and every paper that says one of
them prints what was typed.

(The owner, 2026-12-04: "In the ticket and bill layouts, there are fields for restaurant name and address
and phone number. First split restaurant address and restaurant phone number to be separate elements.
Second provide some where to specify these values (restaurant name, address, number, fax, email, hours,
etc)".)

## Typing them

**Location settings › Restaurant details** (managers; on the Printers card, over Ticket and bill layouts).
The row says what is typed: the name, the street and the phone number.

The page has a box for each detail. The address and the hours take several lines, one line of the paper
for each line typed; an empty line between two others is a gap on the paper. The other boxes are one line.
Nothing is reshaped: a phone number prints as it was typed. An empty box prints nothing.

Nothing takes effect while it is typed. A bar with **Save** comes up at the bottom of the screen once a
box differs from what is saved; leaving the page with changes waiting asks first. Up to 8 lines for the
address and for the hours, 64 characters a line.

## Where they print

- **A bill** is headed with the name (big), the address and the phone number, a line each. That is how a
  bill starts out; nothing has to be laid out for it.
- **Ticket and bill layouts**: on a bill and a receipt, each detail is a piece of the layout by itself:
  Restaurant name, Restaurant address, Restaurant phone, Restaurant fax, Restaurant email, Restaurant
  website and Restaurant hours. Each can be turned on or off, moved, sized, made bold and put in a column
  or a box like any other piece. The fax number, the email address, the website and the hours start
  **turned off**. The phone and the fax number can say what they are ("Phone (781) 555-0100"): the phone
  number starts without the word, the fax number with it.
- **Any paper** (a kitchen ticket, a pack sheet, a bag label too) can say a detail in a custom text or a
  2D barcode: `{location}` is the name, and `{restaurant_address}`, `{restaurant_phone}`,
  `{restaurant_fax}`, `{restaurant_email}`, `{restaurant_website}` and `{restaurant_hours}` the rest. In a
  text the address is on one line ("1 Main Street, Winchester, MA 01890") and the hours a line each; in a
  barcode both are on one line.
- **The guest display** greets with the name, and **the day's report** is headed with it.

In the layout editor the sample paper says the restaurant's own details. While the restaurant has said
nothing of itself the sample shows a made-up restaurant, so that every piece has something to show, and a
piece that prints a detail says so. Each of those pieces has a **Restaurant details…** button that opens
the page over the editor; what is being laid out stays as it is, and once the details are saved the sample
says them. A piece whose detail is empty says "Nothing is typed for it yet, so it prints nothing."

## What was there before

Until this, the top of the bill was a few lines typed under **The bill** ("Top of the bill": the first
line printed big), and a bill's layout had one piece for everything under the name, "Restaurant address &
phone".

- **The lines carry over.** Until the details are saved once, the lines that were typed at the top of the
  bill stand in: the first as the name, the rest as the address. Every bill prints as it did the day
  before. The page shows them in its boxes and says where they came from; a phone number among them
  belongs in its own box. Where no lines were typed, the hub's `POS_LOCATION` stands in as the name, as it
  headed the bill before.
- **Once saved, the details are what prints.** The lines once typed under The bill are kept by the hub and
  print nowhere. The Bill dialog no longer has the box for them; it says where the top of the bill is
  typed now.
- **A layout saved before** is read as today's pieces. One that was never changed is the standard layout
  still. One that was changed keeps its changes: the address and the phone number stand where the one
  piece stood, in its size, weight and alignment, and turned off where it was turned off.

## Not in this

- **The name in texts to customers and in Shipday** is still the hub's `POS_LOCATION`. Using the name
  typed here would change what goes out to customers and to another company, so it waits for the owner's
  word.
- **The address a delivery's distance is measured from** (Location settings › Delivery fee, "Restaurant
  address") is still its own setting. It is one line that a map service must be able to find, and changing
  it looks the distances up again.
- Hours as a schedule the POS acts on (it only prints them).

## For developers

- **Hub.** `pos/restaurant.py`: `Restaurant` (the details), `head()` (the top of a bill nobody laid out),
  `words()` (the placeholders), `carried_over(header, named)` and `MADE_UP` (a sample's restaurant). The
  setting `restaurant` (`clean_restaurant`, in `pos/restaurant.py` too): `{name, address[], phone, fax, email,
  website, hours[], saved}`; `saved` is false until the first save. `pos/api/restaurant.py`:
  `GET /settings/restaurant` and `PUT /settings/restaurant` (manager; a detail left out stays),
  `restaurant_of(app, bill=None)` (the saved details, else the carry-over) and `greeting_of(app)` (for
  what shows the name alone).
- **A bill** carries its restaurant (`Bill.place`, `bill_for(place=)`); `render_bill` prints `head`, the
  first line big only when the restaurant has a name. `pos/printing/layouts/`: the bill's fields
  `restaurant_address` to `restaurant_hours` (`RESTAURANT_DETAILS`), `place_of(bill, place)`, the
  placeholders in `context_of`, and `sample_for_profile(place=)`. Every renderer takes `place`;
  `PrintService.place` is where a queued paper reads it, and `queue(place=)` hands a sample its own.
- **A field that became several** is named in `SPLIT_SINCE` and expanded in `_expand_legacy_elements`;
  `upgraded_layouts` brings a stored profile that still names it up to date when it is read (`GET` and
  `PUT /settings/print_layouts`, and the printing itself), so an untouched one still is
  `is_standard_profile`. `GET /settings/print_layouts` adds `restaurant`: what a sample says, with
  `made_up`.
- **App.** `lib/restaurant.dart` (`RestaurantDetails`), `restaurantDetails` and `saveRestaurantDetails` in
  `lib/api/printing.dart`, `screens/restaurant_details_screen.dart` (a `SaveBarScaffold` page), the row and
  `_openRestaurant` in `screens/location_settings/printers.dart`, its lines in `locationSettings`
  (`lib/setting_search.dart`). `BillDialog.ownTop` is the box for a hub older than the details. In
  `lib/print_layouts/`, `buildInstantPreview(restaurant:)` (`preview.dart`) and
  `PrintLayoutsSettings.restaurant` (`model.dart`); in
  `screens/print_layouts/`, `_restaurant` (`state.dart`), `_restaurantNote` and `_openRestaurantDetails`
  (`restaurant.dart`).
- **Tests.** `backend/tests/printing/test_restaurant.py`, `apps/pos_app/test/restaurant_details_test.dart`,
  and the older hub's box in `apps/pos_app/test/bill_test.dart`.
