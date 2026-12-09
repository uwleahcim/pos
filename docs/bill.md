# The guest's bill

Every check has a **Bill** button beside its total, at the foot of the check. A tap prints the bill: the
check as the hub reckons it at that moment, to the cent, so the paper says what the screen says. Anything
just rung in goes to the hub first, so the last dish is on the paper too. A message at the foot of the
screen says which printer it is coming out of.

The bill reads, from the top:

- **The restaurant's own lines**: its name (big), then its address and its phone number, as typed under
  Restaurant details (`restaurant-details.md`).
- **The table and the time**: "Table 12  4 guests" with the time, the server's name with the date. A to-go
  order is headed with its number and the customer's name ("Order #42  Linda") and how it came in.
- **Where a delivery goes**: on an order that is brought to the customer, DELIVERY, the address, the phone
  number and the note for the driver, between two rules. The bill goes with the bag (`delivery.md`).
- **Each dish** with its quantity and what it comes to. Its choices stand under it, each with what it adds
  ("Brown rice +1.00"); a comp or a discount on the dish is said under it too ("Manager comp -48.00").
- **Subtotal**, then every discount and charge by name, then **sales tax as one line** ("Sales tax 7%"). A
  check a manager marked tax exempt says "Tax exempt" there, with the organisation and its certificate
  number under it (`tax-exempt.md`).
- **TOTAL**, twice the size of the rest.
- **What was paid** ("Paid cash -20.00", with what was handed over and the change when that was typed)
  and **DUE**, or **PAID IN FULL**. A check nobody has paid on says nothing about paying.
- **The guest's points**, where you turned that on (Location › Points › Points on the bill; off to
  start): how many the guest who pays has, what they are worth and what the check earns, as words in the
  middle of the paper (`points.md`, "Points on the bill"), with the bonus of a guest's first check
  where you set one (`points.md`, "Points for a first visit"), the bonus of a guest who came back
  after the days away you set (`points.md`, "Points for coming back"), and "Double points today" where the
  check earns at a slow time you set (`points.md`, "Double points on slow days"). Where you turned that
  on (Location › Points › Slow days on the bill; off to start), a bill that says what its check earns
  also names your slow days, "Double points on Mondays", and after them the dates to come that earn
  more, "Double points on Thu, Dec 24" (`points.md`, "Slow days on the bill" and "More points on one
  date"); a date that comes back every year is named among them in the 30 days before it (`points.md`,
  "A date that comes back every year"), and a date you gave a name says it beside the day, "Double
  points on Our birthday, Fri, Nov 20" (`points.md`, "A name for a date"); a slow time you gave a name
  says it first, "Early bird: double points" with its days under it (`points.md`, "A name for a slow
  time"). Under them, where you
  turned that on (Location › Points › Free dishes on the bill; off to start): the dishes of your list the guest's
  points already get, or how many more points the nearest one takes (`points.md`, "Free dishes on the
  bill"). On the bill of a check with no guest on it,
  where you turned that on instead (Location › Points › Ask for a number on the bill; off to start):
  what the check would earn, what a first visit would earn beside it where you set that, and the asking
  for a phone number (`points.md`, "Asking for a number on the bill").
- **The closing lines** the manager typed ("Thank you!").

Only the right-hand column adds up. A choice's own price and a comp on a dish are words under the dish,
because the dish's amount already holds its choices and the comp comes off under the subtotal, where the
screen takes it off too. So nobody reading the paper counts anything twice.

A table that pays on several checks gets a bill for each: see [split.md](split.md).

A check with nothing on it has no Bill button. A closed check still has one: the paper then says PAID IN
FULL and serves as the guest's copy.

## Where a bill prints

In this order:

1. **The printer the screen keeps for its bills.** Hold the Bill button: a sheet lists the printers by the
   names on their tickets. Pick one and this bill prints there, and the screen keeps it for its next bills
   (the bar's screen prints at the bar, the host stand's at the front). The first choice on the sheet, "The
   location's", gives the screen back to the location's printer. This is kept on the device, like its name.
2. **The location's printer for bills**, set under Location settings (below).
3. **The takeout station's printer**: the counter, where people pay.
4. **The first printer** on the list.

A printer that is no longer there is passed over, so a bill is never refused because of an old choice. When
the printer does not answer, the bill goes to its fallbacks like any ticket, and that copy starts with a
black strip saying whose printer is down, to be torn off before it goes to the table.

## Setting it up

**Location settings › The bill** (managers; on the Printers card):

- **Bills print at**: a printer, or the usual one (the takeout printer, else the first).
- **Foot of the bill**: "Thank you!" to start with. One line each; an empty line between two others is a
  gap on the paper.
- **Print a sample** prints a made-up bill with the foot as typed, at the printer chosen, before anything
  is saved.

Up to 8 lines, 64 characters a line; a line longer than the paper is wide goes on over the next.

**The top of the bill** is not typed here any more: it is the restaurant's name, address and phone number
from **Location settings › Restaurant details** (`restaurant-details.md`), and the dialog says so. The
lines that were typed here before stand in until those details are saved once, so a bill prints as it
did. Only an app on a hub older than the details still shows the box "Top of the bill".

## Not in this yet

- A logo, and the size of the type.
- A tip line or suggested tips (payments are parked).
- Dishes grouped by seat on the bill of a table that pays on one check.
- A record in the order's log that a bill was printed, and by whom.
- Printing a bill from the floor map without opening the check.

## For developers

- `backend/src/pos/printing/bill.py`: `Bill` and `BillLine` (data, like a `Ticket`), `bill_for(check, fields,
  head=, foot=, at=, points=)` from `check_for`'s answer and the order's fields, `render_bill` for ESC/POS
  or StarPRNT, and `SAMPLE`. `points` are the lines about the guest's points and the dishes to be had for them, or the
  asking for a number on a check with no guest (`pos.api.guests` `bill_points`), empty unless the
  location turned them on.
- `PrintService.bill_printer(asked, location=True)` picks the printer; `queue` and `_rendered` take a
  `Bill` as they take a `Ticket` (fallback copies get `reprinted_from`). No buzzer on a bill.
- The builders: `Builder.columns(left, right, bold=, big=, hang=)` keeps `right` at the edge, wraps a long
  `left` onto the next lines and draws the line when it is not plain ASCII (`image_columns`, which a Star
  uses for every line). `image_line` now wraps a drawn line that is wider than the paper instead of
  cutting it off at the edge (`fit`), which also holds for kitchen tickets on a Star; `_split` no longer
  cuts at a line's own indent.
- The setting `bill` (`clean_bill` in `pos/printing/bill.py`): `{printer, header, footer}`. `header` is the top
  of the bill as it was typed before the restaurant's details had a page: it prints only until those are
  saved once (`pos.api.restaurant.restaurant_of`).
  `GET /settings/bill` adds `printers` (`{id, name}`), `prints_at` and `usual`; `PUT /settings/bill`
  (manager) takes any of the three and leaves the rest. `POST /orders/{id}/bill` (`{printer?, check?}`) answers 202
  with the job, `bills` (how many went: one for each check of a split table), `jobs` and `printed_at`
  (`{id, name}`), 404 for no such order, 409 `nothing_on_check`, `no_such_check` or `no_printer`. `POST /print/bill-sample` (manager) prints `SAMPLE` under the lines sent.
- The app: `BillSettings` in `lib/printers.dart`, `billSettings`, `saveBillSettings`, `printBill`,
  `printBillSample` in `lib/api/printing.dart`, `Settings.billPrinter` (the screen's own printer),
  `screens/bill_dialog.dart`, the `_BillButton` on the total's row in `screens/order/ticket_foot.dart`.
- Tests: `backend/tests/printing/test_bill.py`, `apps/pos_app/test/bill_test.dart`.
