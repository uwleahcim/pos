# Discounts, comps and service charges

What moves a price after the menu has set it (architecture page, section 9), as built for phase 1. The
rules are data on the hub; the app only shows what the rules allow and the hub refuses anything else.

## On the order screen

Tap **Discount** on an open check.

1. **Reason.** One of the location's fixed list. A lock on the chip means a manager must put in their PIN
   before it goes on. With this restaurant's defaults:

   | Reason | How much | Who |
   | --- | --- | --- |
   | Manager comp | the whole item or check comes to nothing | manager |
   | Staff meal | always 50% | manager |
   | Loyalty reward | up to 20% or $20 | any server |
   | Promotion | up to 50% or $50 | manager |
   | Service recovery | any percentage, an amount, or a comp | manager |

2. **How much.** A percentage (presets within the cap, or type one), an amount, or a comp, as the reason
   allows.
3. **On.** The whole check or one item. Two comps on two different dishes are fine; a second discount on
   the same dish, or over the whole check on top of one, is refused unless both reasons stack. That holds
   for two screens that give one check the same discount in the same moment too: the hub judges a discount
   against the check and stores it as one step (`adjusting` in `backend/src/pos/api/ops.py`), so one is
   stored and the other is told "cannot go on top of another discount".
4. **Manager PIN.** For a reason that needs one, the manager types their PIN on the spot. The PIN is
   checked by the hub (five misses lock the terminal for a minute, as at sign-in); the check and the
   reports then name the manager. A server's PIN is refused, unless the location handed the servers
   "Approve a discount or a comp" under Location › Who may do what (`roles.md`); the box then says whose
   PIN it takes.

Under the reasons, **Spend points** takes money off the check for the points of the guest whose number is
on it (`points.md`, "Spending points"). It is offered once the owner set what points are worth. Points are
no reason of the list: the hub alone says what they take off, they come off last, and they neither stack
with another discount nor stop one. The row is called **Points**, and a tap takes it off like any other.
Where the owner listed dishes to be had for points (`points.md`, "A free dish for points"), the same box
trades a guest's points for one of a listed dish on the check: a row Points on that dish.

At the foot of the sheet, under "Sales tax", **Tax exempt** marks the whole check exempt from sales tax for
an organisation with a certificate, with a manager's PIN (`tax-exempt.md`).

Every discount and charge is its own row under the subtotal. A discount says what it is on and who approved
it where the check has room for that (`how-much-fits.md`, "Under the dishes of a check"); **History** says both
on every screen. **Tap a row to take it off.** The automatic gratuity comes off only with a manager's PIN; a
delivery fee or a charge staff added comes off freely.

Discounts need a hub or the cloud: a screen taking orders offline (red cloud) cannot apply one, because
nobody can check the PIN. Each discount takes the audit photo like a fire or a void.

## On the check: hold a price

The quick path for one dish. **Hold the price of a line** and a menu opens there with the reasons the rules
allow on one item, each with what it gives and a lock where a manager must approve. With this restaurant's
defaults: Manager comp (free), Staff meal (50% off), Loyalty reward (up to 20% or $20, no PIN), Promotion
(up to 50% or $50), Service recovery (any amount).

- A reason that is complete in itself (a comp, a fixed staff meal) goes straight to the manager's PIN, when
  one is needed, and onto the item.
- A reason with a range asks how much first: a percentage (presets within the cap, or typed), an amount, or
  the whole item where the reason allows it.
- A dish that already carries a discount shows it at the top of the menu with **Take off**; reasons that
  cannot go on top of it are greyed out, as the hub would refuse them.

The line stays on the check, laid out the accounting way (Mike, 2026-11-03). The dish's line shows its
full price, choices included. Under it, each choice that changes the price is a line of its own with what
it changes ("+0.50", not a new total); then each comp or discount, after every choice, with what it took
off in parentheses, "(30.00)"; then the line's state. With a comp or discount on the line, the dish's old
price (choices included) is struck through and the new price sits under it; without one, the dish's line
simply shows its price. The row under the subtotal says the same "(30.00)", and a tap on it still takes
the discount off.

A comp comes off with its dish. Removing a comped dish (or voiding it once it has been sent) takes the
comp off the check too: no row under the subtotal, nothing off the total. The log and the adjustments
report keep the comp as it was approved.

A comp stays with the dish through an edit. Changing a dish (other options, a kitchen note, fewer of a
sent dish) voids its line and adds the changed dish as a new line; the new line says which line it
replaces (`replaces` on the `add_line`), and the hub puts the comp on the new line, on the check and in
its stacking checks, without anyone approving it again. The log keeps both as they happened: the comp as
it was approved, and the edit. The hub's check lists each choice with its label, the price of one and
what it adds for the quantity (`modifiers`), and names the line a comp is on now (`line_id`).

The rest of the line's gestures are unchanged: a tap on the price opens the dish like a tap anywhere on
the line, holding the dish's name drags it, and the quantity and the bin keep their own tap and hold.
Nothing happens on a price while a dish is in hand. Like the Discount button, the menu needs a hub or the
cloud, because somebody has to check the PIN.

## Several dishes at once

For a course that went wrong, or a table's whole round. Hold a dish, tap the others with another finger so
they stack behind it, and let go over **Comp** at the foot of the check (see `location-settings.md`,
"Arranging the check"). One dish let go there works the same.

1. **The dishes.** The box lists what is in hand, each with what it comes to now.
2. **One reason for all of them.** The reasons the rules allow on one item, as buttons, two across on a
   phone, each with what it gives and "PIN" where a manager must approve. A reason with a range asks how
   much once, and that percentage or amount goes on each dish, not across them.
3. **One manager PIN**, when the reason needs one.

Each dish then carries its own discount, exactly as if it had been comped alone: its own row under the
subtotal, taken off one at a time with a tap, and its own line in the report, all with the same reason and
the same manager. A dish that already has a discount the reason cannot go on top of is left as it is; the
button says how many it will go on ("Free · 2 of 3"), and a reason that fits none of them is not offered.
Cancel, or walking away from the PIN, changes nothing. Like every discount it needs a hub or the cloud.

It is one batch of `discount` operations, one for each dish, each with its own `discount_id` and the same
`approval` token; the hub checks each one as it would alone.

## Service charges

- **Automatic**: the hub puts them on by itself when their conditions hold. Defaults: 18% gratuity on
  dine-in parties of six or more (a gratuity: paid to staff, not taxed), and a $4 delivery fee on orders of
  the old `delivery` type (taxed as a service charge). No screen makes such an order any more: a delivery
  is a to-go order that is brought, and what it costs is the fee picked by distance (`delivery.md`, "The
  delivery fee"). An order that carries that fee is never charged the fixed one as well, open or closed:
  the fixed one is not among what such a check closes with.
- **A closed check keeps the automatic charges it was closed with.** The hub writes them into the `close`
  (`charges`: each with its name, kind, value and tax class, `pos.orders.check.closing_charges`), and the
  check reads those from then on, so a gratuity the owner changes next month moves no earlier day's
  totals. Opened again, it is charged by the list as it is, and closes with that. A check closed before
  2026-11-30 has none written and reads the list as it stands.
- **A big party's gratuity goes on for guests somebody counted.** See below.
- **Added by staff**: offered at the bottom of the discount sheet when the rules define any (none by
  default).
- **A percentage goes on a check once**, whoever puts it on. Two people who both added 18% charged the table
  36%, and nothing said so (the shift test of 2026-12-25 put 50.00 of gratuity on a check of 13.90). The
  second one is told "Catering service is on this check already." The same goes for what the hub puts on by
  itself: a gratuity a small party agreed to does not come a second time when two more sit down, and one the
  hub put on is not added again by hand. Taken off, it can go on again.
- **A fixed amount goes on as often as somebody puts it on**: two bottles, two corkages.

### A big party's gratuity

A table opened with a tap counts as many guests as it has seats, and nobody has said that they are there
(`order-details.md`, "A table"). The hub puts no charge on for them that goes by the size of the party. Until
27 December 2026 it did: every check of a table for six had the 18% on it from the first tap, with two guests
sitting there as with six.

- **The check offers it.** The gratuity stands in its own row above the tax, where it will be, with **Add** in
  place of the amount. It is in no total and on no bill. One tap says that as many guests are there as the check
  counts, and it goes on. It asks for no PIN: whoever serves the table knows how many sit there. The amount and
  the total are there at the tap, with no hub in reach as with one.
- **It goes on by itself** once somebody has counted: with **−** and **+** on the check, a host who seats the
  party with a number, a party off the waitlist or out of the reservation book. So it does once as many
  different seats have a dish on them as the charge asks for.
- **It goes off, as before**, with a tap on its row, or when the check counts fewer guests than it asks for. One
  that was taken off is not offered again.
- **Two tables put together** add up what was counted at each. A counted party of six that a table for four
  joins has its gratuity on; two tables for four nobody counted are offered it.
- **The check's history** says who did it: "Counted 6 guests" (`check-history.md`).
- The rules file decides which charges these are: the automatic ones with a `min_party`.

A device whose app is from before this says nothing of who counted, so its tables are charged from the first
tap, as they were. A check that was open while the hub was updated keeps what is on it.

For whoever works on the code: `pos/orders/party.py` says how many guests are counted, and `check_for` puts the
charges on for those. The answer of an open check lists the charges that go on such a check by themselves in its
`charge_table`: what each is, from how many guests on (`min_party`), and where it stands on this one (`stands`:
`on`; `off`, taken off, or put on by hand; `waits`, nobody counted the guests; `few`, it is for a larger
party). The app reads them as `OwnCharge`: `TicketPanel` offers the ones that wait (the row
`charge-waits-<id>`), and `estimateCheck` puts them on and takes them off as the party on the screen grows and
shrinks, with no hub in reach as with one (`offline-totals.md`). A `charge` for a percentage that stands on the
check, or for one the hub put on, is refused with `already_on` (`charges_on` in `pos/orders/check.py`). Tests:
`backend/tests/orders/test_guests_nobody_counted.py`, `backend/tests/orders/test_charge_once.py`,
`apps/pos_app/test/guests_nobody_counted_test.dart`, and the shared examples about a table nobody counted and
about a party in `backend/tests/contract/golden.json`.

## The order of operations

Line discounts, then check discounts spread over the lines in proportion (so each line's tax base is right;
the odd cent lands on the largest line), then charges on the discounted subtotal, then tax on whatever each
class taxes. A comp takes the whole line and its tax with it. A guest's points (`points.md`) are a check
discount that comes off after every other one, whenever it was put on, and off the dishes points pay for
only (nothing off alcoholic drinks unless the owner said so). Points traded for a dish are a line discount
on that dish, for one of it, and come off with the line discounts.

## The rules file

The hub reads `POS_PRICING`, a JSON file with `discounts` and `charges` (the shape `GET /pricing/rules`
returns); without one it uses the defaults above (`backend/src/pos/orders/adjustments.py`). The admin portal
will edit these in phase 2. What `GET /pricing/rules` answers is written down as a type
(`backend/src/pos/api/answers/adjustments.py`: `PricingRulesNow`), and every test that reads it holds it to
that (`answers.md`).

## Reports

`GET /reports/adjustments?since=<ms>` lists every discount and charge on the orders active since then, with
totals by reason, by who applied them and by who approved them, and how many discounts were taken off
again. The audit photo for each one is in `/events/photos` under the operation's id. Points a guest spent
are among them, under the reason `points` and the name Points.

A check voided whole is no sale, so nothing was given away on it. Its discounts and charges stay in the
lists, each row saying `status: void`, and are in none of the totals (`discount_total`, `by_reason`,
`by_staff`, `by_approver`, `charge_total`). The day's report always left them out of its "Comps and
discounts" and its gratuity (`day-report.md`); until 2026-12-25 this report added them in, so a day with a
discounted check that was voided whole read two different figures for its discounts on the two screens.
The check itself is said once, as what it is: under "Checks voided whole" in the day's report.

The same call lists the dishes voided after the kitchen had them, and the app shows both to a manager under
Location › **Voids and comps report**: see `voids.md`.
