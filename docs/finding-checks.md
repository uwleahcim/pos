# Finding a check

The list of checks shows what is open. To find one check among them, or one that is already closed, tap the
magnifier at the start of the row above the list (with no to-go orders to sort, the row is a button that
says **Find a check**).

## The search box

The box takes the place of the row of chips, and the list narrows as the words are typed.

- **What it looks through.** Every open check, however old, and every check that was opened or changed in
  the last 24 hours: closed and voided ones too. (The list itself keeps to the open checks of the last three
  days and says how many are older: `left-open.md`.)
- **What finds a check.** Every word typed has to be somewhere on it, in any order, capitals or not:
  - the customer's name, the table, or the server's name;
  - the name of a party the host seated at the table, from its reservation or the waitlist
    ([Whose table it is](#whose-table-it-is)): `chen` finds the Chens' table;
  - digits: the start of the order number (`4` finds #4, #41, #42), or, with three digits or more, any part
    of the phone number, however either was punctuated (`555-1234` finds `(781) 555 1234`);
  - `#42`: the order number and nothing else;
  - `table`: any check that is at a table (`table b` finds the B tables);
  - `tab`: any bar tab that has not sat down (`bar-tabs.md`). A tab is also found by the name on it, before
    and after it is given a table.
- **What a row says.** Besides what the list always says, a check that is looked for starts with when it
  was opened ("7:42 PM", "yesterday 7:42 PM", "Nov 14, 7:42 PM") and ends with its server's name.
- **Leaving.** The cross at the end of the row, or Escape, closes the box: the list is the open checks
  again.

Tapping a check opens it as ever; a closed one can be reopened from its own screen.

The words are matched on the terminal, over the checks it has read, so typing costs nothing on the network,
and with no hub in reach the box still narrows the list the screen last read.

## Whose table it is

"Which check is the Chens'?" The host knows the party by its name, and the list of checks knew the table
alone. So the check of a table whose party was **seated from its reservation or from the waitlist** says
the party's name after the table, in the list and in what the search finds: **Table A7 · Chen**. Since 24
November 2026. Nothing to turn on.

- Nothing is done for it. The host seats the party as always (**Seat**, then the table;
  `reservations.md`, `waitlist.md`).
- **The name** is the one on the reservation or on the line of the waitlist, whole.
- **Two parties at one table**: both names, the first to sit first ("Omar, Wu"). With more, the first two
  and how many more ("Garcia, Okafor +1"). The search finds the check by any of them, the ones behind the
  count too.
- **A bar tab that sat down** says the name it was opened with the same way ("Table B2 · Linda"). The
  search found it by that name already (`bar-tabs.md`); now the row says why.
- **A walk-in** seated straight from the floor map has no reservation and no party behind it: its row says
  the table alone, as before. So does every to-go order and every tab, whose rows already lead with a name.
- **A closed check still says it**, for the night and the day after: "the Patels paid an hour ago, which
  check was it?" is answered by typing `patel`. After that the hub no longer looks the party up, and the
  row says the table alone. So does every check of **another day** a manager picks from the calendar.
- **It follows the check.** Two tables made one check: the row of the check that is kept says the
  parties of both, and the emptied check's row says the table alone (`guest-list.md`, "When two tables
  are put together"). **Put back** (the party goes back in the book or on the list) takes the name
  off the row. A party seated while the list is open is named on it at once; without the hub's live
  updates it takes as long as the list takes to read again.
- **What the list is told**: for each check, the names of its parties. Never the phone number, never the
  note of the reservation, and no tag: the floor map has the star for a tagged guest and the check itself
  says the tags and the note (`guest-list.md`, "At the table"). Everybody who is signed in and sees the
  list reads the name, as they read it on the floor map.
- **Nothing is written onto the check.** The name is read from the book and the waitlist each time the
  list is read. No bill, no kitchen ticket and no sale changes. (In the guest list a seated party that
  left a number counts as a guest of its check: `guest-list.md`, "Every guest of a check".)
- A device that is not rebuilt shows the list as it was. A rebuilt device with a hub that is not updated
  does too.

## Another day (managers)

Signed in as a manager or an owner, the row has a calendar. Pick a day (up to a year back): the list is
then every check **opened during that day's service**, four in the morning to four the next, the
restaurant's own time, so a check opened at half past midnight is under the evening it belongs to. The
day shows beside the box; its cross comes back to now. The words narrow that day's checks the same way.

## Which checks a list is of

A list of checks is of one of three things, and the call says which:

| The call says | The list is |
| --- | --- |
| `status=open` | the open checks, however old |
| `hours=24` | the checks that changed in the last 24 hours, and the open ones (with a `status`, only those of it) |
| `day=2026-11-14` | the checks opened during that day's service |

With `recent=true` the first two leave out the open checks nobody touched for three days, and say how many
those are in `left_open` (`left-open.md`). The app asks so for its lists and not for its search.

A call that says none of the three (`GET /orders`, or `status=closed` or `status=void` by itself) is
refused: 422 `bad_window`, with a sentence that names the three. Before the audit of 2026-12-24 it was
answered with every check the hub ever took. The audit made up two years of checks (182,500) and
measured it: 597 ms to look them up, then each one replayed from its steps, and the hub remembered only the
2,048 checks it replayed last, so the open checks every screen asks for were pushed out and replayed
again (the open ones are kept apart since: `hub-reliability.md`, "Memory"). No screen asks for that. The
app has sent one of the three since 12 November 2026 (`listOrders` in
`apps/pos_app/lib/api/orders.dart`); a build older than that is older than the sign-in's token as well
(30 November) and was to be rebuilt then (`security.md`, "Who is acting"). With "Show closed" on, such a
build's list of closed checks stops changing.

The rule for later work: a new call that lists orders names what bounds it, and the hub reads nothing
before it knows. `hours` goes up to a year (8,784): whoever asks for a year gets a year, and pays for it.
Test: `test_a_list_of_orders_says_which_orders_it_is_of` in `backend/tests/test_api.py`.

## Late on a busy day

A home screen asks for its list whenever the hub says an order changed, at most once a second: the open
checks, and with **Show closed** on or the search box open, every check of the last 24 hours. Late on a busy
day that second list is 600 checks and a megabyte and a half (2,627 bytes a check; 122 kB compressed).

Until the shift test of 2026-12-25 the hub wrote the whole list for every one of those reads, every check
with every dish, and only then found that the screen had it already: an answer of "nothing changed" cost
what a full one did, 80 ms of the hub's one processor at 600 checks, more with every check of the day.
Twenty screens reading took all of it, and a dish rung in was answered after seconds where it had been
20 ms.

Now the hub keeps the last answer to each list, with what it was made of:

- **Nothing changed: nothing is written.** The hub looks how things stand (a few small questions to the
  database, no check is read) and, where that is how they stood for the answer it kept, gives that answer:
  `304` to a screen that has it, the kept bytes to one that has not.
- **Twenty screens at once: one works.** Screens that ask for the same list in the same moment (the hub
  tells them all of a change together) wait for the one that is writing it and take its answer.
- **One check changed: one check is written.** The answer is put together from its checks as they were
  written before; a dish rung in writes one check of the 600. The list is then hashed and compressed anew
  as a whole, which is what a change still costs.
- **The same answer, to the byte.** The bytes and the `ETag` are the ones the hub sent before, so no app
  has to be rebuilt, and a screen keeps the list it holds across the update.

Measured on a made-up day of 600 checks, 400 of them open and 200 closed (the hub's own processor time for
one read; the practice hub on a shared machine, load average 13 to 17, 2026-12-25):

| | before | now |
| --- | --- | --- |
| a read when nothing changed (`304`) | 83.8 ms | 4.0 ms |
| a full read | 88.2 ms | 4.5 ms |
| a read after one dish was rung in | 102.3 ms | 33.5 ms |
| twenty screens asking in the same moment after one dish | 1,975 ms | 140 ms |
| the open checks only (400 of them) | 62.8 ms | 3.5 ms |

While twenty screens each asked for the day's list once a second and four terminals rang checks in, each
with a pause of 0.1 to 0.3 s between two batches of dishes, for half a minute, twice over:

| | before | now |
| --- | --- | --- |
| batches of dishes the hub took in the half minute | 36 and 38 | 424 and 400 |
| 95 in 100 of them were answered within | 8.6 s and 8.3 s | 0.28 s and 0.36 s |
| the slowest | 10.2 s | 0.86 s |
| a screen had its list after (median) | 5.4 s and 5.0 s | 0.11 s and 0.20 s |

With no screen reading, the same terminals got 506 to 550 batches through in the half minute, 95 in 100
within 0.06 s, before and now alike. So twenty reading screens still cost the terminals a fifth to a
quarter of the batches they get through, where they cost more than nine tenths.

What a list is made of, and so what makes the hub write again (`Stands`): which checks the index picks
and how far the history of each goes (its `version` and `tip`), so also a closed check that leaves the
last 24 hours by the clock alone; the names of the parties seated on them, which are on no check; the
log's cursor, which the answer carries; and the taxes and the rules that what is still to pay on a to-go
order is reckoned by.

What stays in the hub's memory: the answers to the eight lists asked for last (`KEPT_LISTS`), each with
its checks as written; the day's list above is about 2 MB. A list of more than 2,000 checks
(`KEPT_CHECKS`; a year of checks, for whoever asks) is written for each caller as before and nothing of it
is kept. A hub that restarts has kept nothing and writes each list once. A list that is not `brief` is
written whole each time; no screen asks for one.

Not done: the screens still take the whole list at every change, a megabyte and a half to unpack and
read on each screen that shows closed checks. A smaller answer (closed checks without their dishes) would
end that, and needs the apps rebuilt.

For developers: `Lists`, `Stands` and `Part` in `backend/src/pos/api/orders.py`; `answered`, `written_from`
and `as_json` in `backend/src/pos/api/conditional.py`; `OneWorking` in `backend/src/pos/api/sales.py`.
Tests: `backend/tests/test_day_list.py`.

## On the wire

- `GET /orders?day=2026-11-14&brief=true`: the orders opened from 04:00 on the 14th to 04:00 on the 15th
  (`POS_TIMEZONE`), any status unless `status` says one. `hours` adds nothing to `day`. A day that is not
  one is refused (422).
- Every order of a `brief` list carries `opened_ms`, the wall-clock time it was opened. An app on a hub
  from before this shows no opening time, and a day picked from the calendar lists nothing (the app sends
  `hours=24` along with `day`, so such a hub answers with a day of orders, not all it ever took, and the
  app leaves out what carries no opening time).
- The search itself asks for `GET /orders?hours=24&brief=true`, the list **Closed checks** (once "Show
  closed") already used, and is answered `304` until something changes.
- A check of a `brief` list that a party was seated on carries `seated`: the names of its parties, the
  first to sit first, each once (`names_by_check` in `backend/src/pos/api/seated.py`). A check nobody was
  seated on has no `seated`, and neither has an order read by itself or a list that is not `brief`. The
  names come from `Reservations.seated()` and `Waitlist.seated()`, which look at today's and yesterday's
  parties; the number, the note and the tags are not told. App: `Order.seated` and `Order.tableNames`
  (`lib/api/order.dart`), `checkMatches` (`lib/check_search.dart`), `_whose` in
  `lib/screens/orders/check_row.dart`; the list reads again when the change feed says `reservations` or
  `waitlist`. Tests: `backend/tests/orders/test_guest_tags.py` ("in the list of checks"),
  `apps/pos_app/test/check_by_guest_test.dart`.
