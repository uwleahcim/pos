# The customers from before this POS

The restaurant had customers long before its first order here: the ones in the POS it used before, and the
ones who order on the website. Since December 2026 their list can be loaded into the hub, so that a number
this POS has never taken an order from already has a name when it calls.

**What a loaded customer gets.** Nothing new to look at: the same places as any customer (`customers.md`).

- The to-go form of their call, or of their number typed on an order, fills in **their name**, and their
  **e-mail address** and **delivery address** where the list has one.
- The line on how well the restaurant knows them counts the orders from before: `38 orders since Mar 2012,
  the last on 12 Oct, all before this POS`. Once they order here, both are counted, and it says how many
  were before: `40 orders since Mar 2012, the last on 3 Nov, 38 of them before this POS`. Where the list
  does not say when somebody first ordered (the website only says when they ordered last), "since" is left
  out, never made up.
- **Their note**, where the list has one ("NO MSG"), is the note of that customer: on the form, in the strip
  over their order, and for a manager to change like any note.

What somebody says on an order here is newer than the list and wins: a customer who gives another name or
another address is that from then on, as with every customer.

## The sheet

One file, CSV (what a spreadsheet saves as "comma separated"), one row a customer. The first row names the
columns; the hub reads these and passes over any others:

| Column | What it is |
| --- | --- |
| `phone` | The customer's number. **Has to be there.** Any way of writing it: only the digits count, and a 1 in front of a ten-digit number is left off, as everywhere in the POS. A row with fewer than 7 digits or more than 15 is left out, and so is a second row of a number already read |
| `name` | Up to 60 characters |
| `email` | An address that is none (no `@`, a space in it) is left empty |
| `address` | Where they have things brought, on one line, up to 200 characters |
| `note` | One line, up to 120 characters: what the POS keeps as the customer's note |
| `orders` | How many orders they placed before this POS. A sheet with `orders_old_pos` and `orders_website` in its place is read too, the two added |
| `first_seen`, `last_seen` | The days of their first and their latest order, as `2024-03-09`. Empty, or a day that cannot be (before 1990, after today), is "not known" |

**A payment card number is never kept.** A name, an address or a note with a run of 13 to 19 digits in it
is left empty, and the hub says how many it found. Take them out of the sheet as well: the hub does not
keep them, the sheet still does.

For this restaurant the sheet was made once, from the old POS's customer file and GloriaFood's export of
its clients (2 December 2026). That work, the two files and the sheet are not in this repository and must
never be: they are real people's names and numbers.

## Loading it

On the hub, after `sudo hubctl update` has brought this in:

1. **Copy the sheet onto the hub.** From the Mac that has it, in Terminal:
   `scp customers-combined.csv <your user on the hub>@172.19.1.179:`
2. **Look first.** On the hub: `sudo hubctl customers import customers-combined.csv`. It changes nothing
   and says what it would do:

   ```
   The sheet: 18,861 rows, 18,861 customers with a phone number.
   Would add 18,861, change 0, take off 0 (no longer in the sheet); 0 already as the sheet has them.
   Notes: 1,262 in the sheet. 1,262 would be written; 0 already there; 0 left alone, where somebody wrote the customer's note in the POS.
   Nothing was changed. To do it, run the same line again with --apply at its end.
   ```

3. **Load it**: `sudo hubctl customers import customers-combined.csv --apply`. It takes a few seconds; no
   restart, and the screens need nothing: the next call or typed number shows the customer.
4. **Take the sheet off the hub again**: `rm customers-combined.csv`. The hub has what it needs in its
   database.

`sudo hubctl customers` (or `customers status`) says how many are loaded. What is printed is always how
many, never who: no name and no number goes onto the terminal or into the hub's log.

## What a load does

- **The sheet is the whole list.** A customer in the sheet is added, or changed where the sheet says
  something else than the hub has; a customer the hub has from an earlier sheet and this one no longer
  names is taken off. Loading the same sheet twice changes nothing the second time. So a mistake in the
  sheet is put right in the sheet, which is then loaded again.
- **A sheet that cannot be the list changes nothing**: an empty file, a file with no `phone` column, a file
  with no row that has a number. (Loading an empty file is not how the list is taken off: `forget` is.)
- **Notes.** A note of the sheet is written where the number has no note of its own: none was ever written,
  or the one it has came from an earlier load and nobody changed it since. **A note somebody wrote in the
  POS stays**, and so does a note somebody took off: the sheet does not bring it back. A note of an earlier
  sheet that this one no longer has, and that nobody changed in the POS, is taken off again. The hub says
  how many it wrote, how many it left alone and how many it took off. A note that came with the list says
  `Customer list` as who wrote it.
- **The orders taken here are not touched**, by a load or by anything else on this page. The list is a
  separate, small thing beside them.

## What it is not

- **Not the guest list.** Location › Guests (`guest-list.md`) counts visits to this POS, and a customer of
  the sheet is in it from their first order here, like anybody. Their note is already theirs then.
- **No points.** Points are earned on checks paid here (`points.md`). A customer of the sheet has none, and
  their first paid check here is a first visit to the points, bonus included where you set one.
- **Nobody is written to.** The sheet's e-mail addresses are for the order's own e-mail (`order-details.md`).
  Whether a customer agreed to marketing is not loaded and nothing here sends any.
- **No money.** What a customer spent before is not loaded: no report here counts it.

## Taking it off

`sudo hubctl customers forget` asks first, then takes the whole list off the hub (`--yes` does not ask),
and with it the notes that came with the list and that nobody changed since. The orders taken here stay,
and so does every note somebody wrote or changed in the POS. A customer of the list who has ordered here
in the meantime is a customer like any other, by those orders.

## How it is kept

- One table, `customer_before` (migration 4, `migrations.md`): the number's digits, the name, the e-mail
  address, the address, the count, the two days, and when the row was loaded. It is in the hub's database,
  so in every backup and on the second hub. The standby takes no load: `hubctl` says to run it on the hub
  in charge.
- A load is one transaction: the list is as the sheet has it, or as it was.
- `GET /customers/lookup` says `before` for a number of the list: `{"orders": 38, "first_ms": ..., "last_ms":
  ...}`, each moment noon of that day on the restaurant's clock, null where the list does not say; `before`
  is null for a number the list does not have. `orders`, `first_ms` and `last_ms` of the answer itself stay
  the orders taken here, so a screen from before this reads what it always read. `known` is true for a
  number of the list, and `name`, `email` and `address` are the list's where no order here has one.
- The sheet goes from `hubctl` to the API's own program on its standard input (`python -m
  pos.customers_before`), never onto a command line, and is kept nowhere but the table.

Code: `backend/src/pos/customers_before.py` (reading a sheet, the store, the program), `customer_card` and
`CustomerNotes.fill` in `backend/src/pos/customers.py`, `pos/migrations/m004_customers_from_before.py`, the
`customers` command in `infra/hub/hubctl`; `CustomerBefore` and `CustomerCard.summary` in
`apps/pos_app/lib/customers.dart`. Tests: `backend/tests/orders/test_customers_before.py`,
`backend/tests/migrations/test_m004_customers_from_before.py`, `backend/tests/hub/test_customers.py`,
`apps/pos_app/test/customers_test.dart`. Every test uses made-up people.
