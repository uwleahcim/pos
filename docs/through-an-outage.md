# A check through an outage

The owner, 2026-12-24: "If something does break, break gracefully and fully recover."

While no hub answers, a device with a saved menu goes on taking orders down and sends them when a hub is
back (`outbox.md`, `offline-runbook.md`, `adr/0006-capture-only-terminal-mode.md`). This page is about the check itself in that time: what the screen
of a check shows when no hub can be asked for it, what it says about how old that is, and what happens when
the hub is back. Since 2026-12-24 (audit of that day, round 7, first part).

## A check this device read before opens as it was read

The app keeps the last answer a hub gave for each check it opened (`orderHeld`, `checkHeld` in
`lib/api/orders.dart`). When no hub answers, the screen of that check shows this copy: its dishes, what was
sent, what it comes to. Before, its place showed a mark that turned for as long as the outage lasted, with
no words, and the title said "Order".

- **The bar says when it was read**, under the title, in the colour of trouble: "The hub is not answering:
  this check is as read at 17:02". On a device that takes orders down meanwhile: "As read at 17:02. Nothing
  prints, cash only, prices are estimates". A phone's bar keeps "As read at 17:02" and gives up the rest
  (`asReadWords`, `asReadBriefer` in `lib/screens/bar_note.dart`). Another screen may have added to the
  check since; the time is what tells a server how far to trust it.
- **A check that stood open when the hub went says the same**, from the next time it is asked for and gets
  no answer. Nothing under the bar moves when the line comes or goes (`nothing-shifts.md`).
- **What is rung meanwhile is laid over the copy** and kept in the queue of taps, as on any check. The total
  is worked out again on the device and says "(updating)" until a hub has priced it.
- **In an outage that is already known the copy stands from the first frame.** The screen does not wait
  for every address of the hub to run out of time once more before it shows what it has. The hub is asked
  behind it all the same.
- **With a hub answering, the hub is asked first.** A copy is for an outage: an old check is not flashed
  before the check as it is.

The copy is in the app's memory, not on the disk: it is there for the checks opened on this device since
the app was started (the app keeps the 64 answers it used last, of every kind, and a check is two of them).
A check never opened here, and any check after the app was closed and opened again, has no copy.

## What is rung in keeps its price

What a dish costs, and what each of its choices adds, was known to the screen it was rung in on and to nobody
else until a hub had priced it. So a table that was opened in an outage, sent, left, and opened again to pay
stood there with every dish on it and no price: "Subtotal 0.00", "Total 0.00". Nobody could tell the table
what it owed, the choices were gone from under the dishes, there was no button for the bill, and Close took it
for a check that owes nothing (seen on the app's own screens in the shift test, 27 December 2026).

- **The check says the same whenever it is opened on this device**: the price of each dish, its choices, the
  tax, the gratuity, the total.
- **Also after the app was closed**, or a tablet ran out of power: it is on the disk with what waits to be sent.
- **A dish that goes to another table's check has its price there.** A comp on it shows there only once a hub
  has answered.
- **The hub is told none of this.** It prices each dish itself when it is back, and its price is the one that
  counts from then on (`outbox.md`, "What a dish costs").

## A check this device never read says so

With no copy and no hub, the place of the check says **This check could not be read. What you add is kept.**
with **Try again** under it, in the look every such place has (`one-look.md`, "A place the hub could not
fill"). Try again shows the reading mark while the hub is asked. The place fills by itself when a hub
answers.

Once a dish is rung on it, that dish stands where the check goes, and the bar says so: "This check could not
be read: only what you added shows" ("Only what you added shows", then "Not read", where room is short;
`notReadWords`). Before, one pot of tea stood there as if it were all the table had.

The check is still called what the list of checks last called it: "Table A1 · open", with its seats and
courses, so what is rung goes to the right seat and course. Before, a table's check stood there as a to-go
order with no number, with a name and a phone to fill in. The list's own copy of the dishes is **not** shown
as the check: the list is read without prices and without the choices made for each dish, and a dish shown
without its "no peanuts" would be worse than a dish not shown.

A check started on this device during the outage says none of this. All of it is here.

## When the hub is back

- **The check is read anew by itself**, and the line in the bar goes.
- **What hangs on the check comes with it in one step:** the customer's note and points, the calls, the
  texts, who sits at the table. They are asked for before the fresh check is drawn, for at most 400 ms, so
  none of them drops in a moment later and pushes the check down.
- **A hub that answers and has no such check** takes the copy down: the screen is back on the reading mark,
  as for any check a hub does not have yet. The bar never goes on saying that no hub answers once one does.
- **What the hub would not add is listed by check.** What was rung in during the outage goes to the hub
  now, and a check somebody voided at another screen meanwhile takes none of it. One line says
  how much was refused ("3 not added, on 2 checks", with Show), and the status card lists it a row a
  check, with what and why, until each is dismissed (`docs/outbox.md`, "What a hub did not add"; second
  part of the round).
- **A check somebody closed meanwhile takes it, and is open again.** The dishes rung in during the outage
  land on it, the kitchen gets its ticket, and the hub opens the check again by itself: it is back on the
  floor map with what is owed (`docs/voids.md`, "A closed check that takes a dish").

## A saved read does not wait out a hub that is known to be away

A read the device keeps a copy of on its disk (the menu, a dish, the floor, the staff, the settings a
screen starts from) is answered from that copy at once while the outage is known, and the hub is asked behind it
(`_repeated` in `lib/api/transport.dart`). When it answers, the bar clears and the next read is fresh.
Before, every such read first waited two seconds at each address of the hub, at every tap, for as long as
the outage lasted.

- One call behind per read at a time: three taps on the same dish ask the hub once.
- A device that has just started, and does not know yet whether a hub answers, asks the hub first.
- A copy that cannot be read is no answer: the hub is asked, and waited for.
- A read with no copy waits for the hub as before. There is nothing else to show.

## Not done

- **A check never opened on this device cannot be shown in an outage.** The list of checks has every open
  check's dishes, without prices and choices; whether to show those, marked as such, is the owner's call.
- **The copies are lost when the app is closed.** Keeping them on the disk is a later part.
- **Signing in with no hub** is a separate decision (the audit's report, "What needs you").
- The home screen's list does not say how old it is while no hub answers.

## What holds it

`test/through_an_outage_test.dart`: every sentence above with a test that was written first and seen to
fail; `test/left_in_an_outage_test.dart` for the prices. The pictures of each state, before and after, were
looked at for the pull request.
