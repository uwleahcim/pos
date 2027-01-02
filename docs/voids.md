# Voids of sent dishes

Taking a dish off after the kitchen has it is money leaving the register after the food was made. Since
2026-11-15 it takes a reason, by default a manager's PIN, and it shows in a report. The rules are a location
setting on the hub; the app asks first and the hub refuses anything the rules do not allow. Whose PIN it
takes besides a manager's and an owner's is the power "Approve a void" under Location › Who may do what
(`roles.md`): nobody else's, until the location hands it out.

**A dish the kitchen has not seen is not a void.** It comes off the check with nothing asked, as before
(the log keeps it as `removed`), and the report lists it under "Taken off before sending" (see "The
report"). Everything else below is about dishes already sent.

## On the order screen

A sent dish is voided the same ways as before: the bin on its line (a tap for one fewer, a hold for all of
it), Delete or Backspace with the keyboard, or a smaller quantity typed.

1. **Why.** A box names the dish and shows the location's reasons as buttons, two across on a phone. A tap
   on a reason is the operator's word for the void. **Keep it** walks away; the keyboard's focus starts
   there, so Enter never voids a dish by accident. The reasons to start with: Guest changed mind, Rung in
   wrong, Kitchen error, Out of stock.
2. **Manager PIN**, unless the location lets servers void. The manager types their PIN on the spot, as for
   a comp. The hub checks it (five misses lock the terminal for a minute, as at sign-in); a server's PIN is
   refused. The approval is good for voids on that one order for ten minutes, and for nothing else.
3. The VOID ticket prints as before, in reverse, at once.

The voided line stays on the check, struck through, with its reason: "void · Kitchen error".

**Fewer of a sent dish** is a void of the difference: three teas down to one asks the same two questions,
then voids the three and sends one again on the same ticket. The report counts two.

**More of a sent dish** is no void and asks nothing. The kitchen has the one, so the extra ones are a dish
of their own beside it: they wait to be sent like any dish just added, and the next ticket says only them.
What happens when another screen sent the dish a moment before is under "More of a dish the kitchen has".

**Several dishes at once.** Hold a dish, tap the others with another finger so they stack behind it, and
let go over **Void** at the foot of the check (see `location-settings.md`, "Arranging the check"). The box
asks why once and names the dishes ("Void 2 dishes?", then "1 × Peking Duck, 1 × Hot tea."), the manager
types their PIN once, and one VOID ticket prints at each station that had any of them. Dishes in the stack
that were not sent yet just come off, and the box says how many those are. Keep it, or walking away from
the PIN, leaves every dish where it was. With none of the dishes sent the place reads **Take off** and
nothing is asked. One dish let go there is voided like a hold on its bin. The report lists each dish as a
void of its own, all with the same reason and the same manager.

**Changing a sent dish** (its choices, a note) is not a void. It still voids the line and sends the changed
dish in its place on one ticket, and nothing is asked, as long as the quantity does not go down and the dish does
not come to less: a smaller size, or an add-on taken off, takes money off the check and asks the two questions (see
"What counts as a void"). **Update with nothing changed** leaves the dish alone. Until 28 December 2026 it voided the
dish and sent the very same one again: a VOID and a new ticket at its station, for somebody who had only looked.

**With no hub or cloud answering**, a sent dish cannot be voided where a manager must approve: nobody can
check the PIN. The screen says so. Tell the kitchen by hand and void the dish when the connection is back.
Where the location lets servers void, the void is queued with its reason like any other operation.

## Setting the rules

Orders screen › **Location** › **Voids** (manager PIN).

- **A manager approves each void**: on to start. Off, whoever is on the check voids a sent dish with a
  reason alone.
- **Reasons**: rename, remove, add, up to twelve (a screenful of buttons on a phone), at least one.
- **Closing a check nobody paid**: the reasons a manager picks from there, a list of its own edited the same
  way. To start with: Left without paying, Pays later, Other. See "Closing a check with money owed".

The hub keeps them as the `voids` setting (`GET`/`PUT /settings/voids`: `approval`, `reasons`,
`unpaid_reasons`) and holds every void and every close to them from the next one on. A void or a close in
the order log carries its reason's id and the name it had then, so renaming or removing a reason changes
nothing already recorded. An app from before the second list saves the first one alone, and the hub keeps
the second as it stands.

## The report

Orders screen › **Location** › **Voids and comps report**, for today, the last 7 days or the last 30.

- **Voids**: what they came to and how many, added up three ways (by reason, by who voided, by the manager
  who approved), then every void: when, the table or order number, the dish and how many, the reason, who
  voided it and who approved it.
- **Taken off before sending**: dishes rung in and taken off again before the kitchen saw them. Nothing
  printed and nothing was asked, so no other report shows them. What they came to and how many, added up by
  who took them off and by check, then every one: when, the table or order number, the dish and how many,
  who took it off and how long it had been on the check. The list starts with the dish that was on its check
  the longest, because a dish taken off an hour after it was rung in is worth a question and one taken off
  ten seconds later is a slip of the finger.
- **Typed prices**: off-menu dishes and market prices, whose price was typed by whoever rang them in.
  What they came to and how many, added up by who rang them in, then every one (see `off-menu-dish.md`).
  They are sales, not something taken off: the list is there because the menu could not check the price.
- **Comps and discounts**: the same three totals for what is on the checks (see `discounts.md`).

A check voided whole is no sale, here as in the day's report: its comps, discounts and gratuity and its
typed prices are in none of these totals, so for one day this report and the day's report give the same
figure for what was taken off. The hub still lists each such row (`status: void`).

A tap on a void, or on a dish taken off, opens the whole history of its check: what else happened to it,
before and after (see `check-history.md`).

What counts as taken off: the whole line removed, and fewer of an unsent dish (three teas made one counts
two). What does not: a dish changed for the same dish with other choices, and more of a dish. Nothing new is
asked on the order screen: the app says who is signed in when a dish comes off, no more. A dish taken off by
an app older than this list has no name on it, so its row says who rang it in instead ("rung in by Amy").
An app newer than its hub shows "This hub is older than this list" in the section's place.

It reads `GET /reports/adjustments?since=<ms>`, which now also returns `voids`, `void_total`, `void_count`,
`voids_by_reason`, `voids_by_staff` and `voids_by_approver`. Voids are counted from `since` by when they were
made, whatever the age of their order. A void made before reasons were asked shows under "No reason
given". The audit photo of each void is in `/events/photos` under the operation's id, as before.

For dishes taken off it returns `taken_off` (one row for each time: `order_id`, `table`, `order_no`,
`customer_name`, `line_id`, `item`, `qty`, `amount` before tax, `by`, `by_id`, `rung_by`, `device`, `at_ms`,
`on_check_ms`, `status` of the order), `taken_off_total`, `taken_off_count`, `taken_off_by_staff` and
`taken_off_by_check`, counted from `since` the same way. The rows come from `pos/orders/taken_off.py`, which
reads what the log's replay keeps on each line: `removed` (who took an unsent line off, and when) and `cuts`
(each time its quantity went down before it was sent). The app puts `by` and `by_id` on every `void_line`
and on every `set_line` that changes a quantity; the hub takes them as said, as it does for who rang a dish
in. The older key `removed` of the same report is something else: discounts taken off a check.

What the report answers is written down as types (`backend/src/pos/api/answers/adjustments.py`:
`Adjustments`), and every test that reads it holds it to them (`answers.md`). A row calls its check by its
table, its number and the customer's name only where each is of the kind an order's own answer declares.
A void says its reason in words or none, and who approved it by id and name or nobody (`operations.md`,
"The adjustments, the kitchen's times and the suggestions").

## How the hub checks a void

`pos/orders/voids.py`, called for every batch a terminal appends, before anything is stored:

- A `void_line` on a line that is active and already sent needs `reason`, the id of a reason on the
  location's list, and, with `approval: manager`, an `approval` token from `POST /approvals` with purpose
  `void` for that order. The hub swaps the token for `approved_by` (who it was) and adds `reason_name`;
  nothing a terminal says about approval itself is kept, and the token never reaches the log. The token is
  no sign-in: every back-office call turns it away (`roles.md`, "An approval is not a sign-in").
- It is not a void when the same batch adds a line that `replaces` the voided one, holds at least as many
  and comes to at least as much: that is a change. Fewer in its place, or a cheaper dish, is a void, and
  takes the reason and the PIN (see "What counts as a void").
- A void the rules refuse is left out and reported back with its problems (`unknown_reason`,
  `needs_approval`), like a refused discount. The line that would have replaced the dish is left out with
  it, so the check stays as it was.
- A void of a line the hub does not know yet is stored as it comes: a void always wins in the log.
- Whether the kitchen has the dish is asked and the batch is stored as one step, under the lock every
  `fire` takes (`holding` in `pos/orders/on_hold.py`). Two screens on one check in the same moment, one
  sending and one taking a dish off or voiding the check, are judged one after the other: the dish comes off
  before it is sent, or the void is asked for its reason and its PIN. Before 2026-12-25 both were taken, and
  a dish came off with nothing asked while its ticket printed. A payment or a dish that is not sent,
  arriving in the same moment as the void of its whole check, is not held by this lock.

An app that has not been rebuilt since this change still sends voids without a reason. The hub refuses
them and the dish stays on the check, with the refusal in the status bar: rebuild the app.

## What counts as a void

Since the audit of 2026-11-29 the hub judges every road to the same end by the rules above
(`backend/tests/orders/test_void_ways_round.py`):

- **Fewer of a sent dish, set on its line** (`set_line` with a lower `qty`) is refused (`sent_fewer`): the
  app never sends one; it voids and sends again, which is judged as a void.
- **A sent dish changed into a cheaper one** is a void: the line that takes its place must hold as many
  and come to as much, or the batch needs the reason and the PIN.
- **What takes its place has to be there, and stay.** The line that covers a sent dish is a new dish on the
  check: one sent under the name of a line the check already holds, or rung twice in the batch, adds
  nothing and covers nothing. And it covers only as the batch leaves it: taken off again or made fewer
  further down the same batch, it covers nothing, and the sent dish needs its own reason and PIN. Nor does
  one the batch takes off before it rings it: the log reads a dish taken off ahead of itself as one that
  never came. A refused void takes the line that was to replace the dish out with it, and whatever the
  batch said of that line, before it or after.
- **A batch is judged in the order of its stamps**, the order the log reads it in, whatever order a screen
  lists it in (ours list as they stamp). So a void listed first and stamped last is judged after the dish
  and the `fire` it follows: the void of a sent dish. A dish changed twice while no hub answered still
  arrives as one batch and is still no void, each change worth as much as the dish before it.
- **The dish that took a sent dish's place** counts as sent while it stands in for it, sent itself or not:
  taking it off is a void. Otherwise a dish could be swapped for another and that one taken off for free.
  The hub writes `stood_in: true` into such a void when the dish was never sent itself, so it reads as a
  void (reason, who approved, the Voids report and the check's history) and not as a dish taken off before
  the kitchen saw it; the kitchen is told nothing, for it never had that one. Until it is sent it does
  not go to another check either (`invalid_line` / `not_sent`, `moves.md`): there nothing would say what
  it stands for.
- **The whole check voided** (`void_order`) needs the reason and the PIN once the kitchen or the till has
  seen it: a sent dish still on it, or a payment. An empty check is voided freely. The hub's own voids (an
  online order cancelled at the restaurant's site) are written by the hub and are not asked.
- **A closed check opened again** (`reopen`) needs a manager's PIN (`POST /approvals`, purpose `void`)
  where voids do, and the hub writes who it was (`approved_by`) for the check's history. Where the location
  lets servers void with a reason alone, they open a closed check again without one. The hub opens one by
  itself, with nobody asked, when a dish lands on it: see "A closed check that takes a dish" below.
- **A voided check takes nothing more**: a dish, a change to a dish (`set_line`), a payment, a discount
  or a charge sent to it is refused (`order_voided`). Its screen says so where the menu stood, and has no
  **Reopen**.

The hub also writes `sent: true` into the void of a dish the kitchen has (only the hub writes `sent` and
`stood_in`: from a screen both are dropped). Replaying the log goes by the
stamps, and a screen whose clock runs slow can stamp its void before the fire, or before the dish itself:
with the hub's word the line is a void on every later reading all the same, with its dish, its reason and
who approved it (`backend/tests/test_skewed_void.py`).

Since 2026-12-25 the hub says it the other way round too: `sent: false` in the take-off of a dish that is
on the check and that the kitchen does not have. A Send for the check, tapped on a tablet whose clock runs
slow, can reach the hub after the take-off with a stamp before it. Nothing prints for the dish and nothing
was asked, which is right. But by the stamps alone the dish read as sent and then voided: struck through
with no reason and no manager, and listed in the Voids report against whoever took it off. With the hub's
word it reads as it happened, a dish taken off before sending: on the check, in the report ("Taken off
before sending") and in the check's history, where the Send names only the dishes that went. A take-off
stored before that day carries no word and reads as it always did, by the stamps; so does the take-off of
a dish the hub does not know yet.

Several dishes voided together are one batch of `void_line` operations with the same `reason` and the same
`approval` token. Nothing in the hub is special for it: a token is good for every void on its order until
it runs out, and the print service makes one void ticket for each station out of a batch
(`backend/tests/orders/test_lot.py`).

## Both or neither

Changing a dish the kitchen has, or taking one off a line of two, is two steps of one batch: the old line is
voided and a new one rung in its place (`replaces`). The check gets both or neither.

- **A void that is refused** (no reason, no PIN) takes the line that was to replace the dish out with it,
  as above.
- **A new line that is refused** leaves the old dish on the check as it was. Its void is refused too
  (`invalid_void` / `not_replaced`, "That dish stays on the check as it was."), before anybody asks why it was
  voided, and no VOID ticket prints. This is what happens to a change to a choice that has sold out. The
  screen's list of what was not added has both steps, each with why (`outbox.md`, "What a hub did not add").
- **Fewer of a dish that is sold out by now is no new sale.** Two were made and one goes back: the one that
  stays keeps the price it was sold at, whether the dish is 86'd, off sale or deleted, or a choice of it is.
  So does the same dish sent again with a note for the kitchen. More of it, or another choice, is a new sale,
  and the menu says no.
- **A dish changed twice while no hub answered** goes by the last change. Where the hub refuses only the
  first one, the last takes the place of the dish on the check. Where the dish that was refused was then
  taken off again, nothing was to stay, and the void of the old one is judged like any.
- **What is said of a changed dish that never came is said of the one that stayed.** A comp, another seat, a
  hold (the next fire leaves that dish then), and the reason and the PIN it was sent back with. One thing is not
  read so: another number of a dish the kitchen has. That is refused with the change.
- **That holds from one call to the next.** What was rung in during an outage reaches the hub in several calls,
  and a box can be open on the changed dish while the hub says no. The next step then names a dish the hub
  never took. It remembers whose place that one was to take, and reads what is said of it as said of the dish
  that stayed.
- **Nothing comes beside a dish that stays.** Where a later rule refuses the first change (none of the new dish
  is left, no manager had approved), the second one in the same call is refused with it: "That dish stays on the
  check as it was ..." The check says so, and the dish is changed again there.
- **One dish at two screens is one dish.** Two servers each take the one that goes back off a line of two, or a
  handheld that was out of reach says what the register has changed since. What reaches the hub first stands.
  What the other screen says of the dish it still shows (changed, taken off, more of it, another seat) is refused,
  a change with both its halves, and the words say how the dish stands now:
  - "That dish was changed at another screen meanwhile. See how it stands now, and change it again."
  - "That dish was taken off at another screen meanwhile. Ring it in again if the guest wants it." A dish that a
    manager took off is not brought back, and cooked again, by the change of somebody who has not seen that. Who
    takes it off as well has what they want: nothing is said, and the first void stands, with its reason.
  - "That dish went to table A4. Change it there." The same for a dish that was changed there before or after.
- **A comp finds the dish as it is now**, whatever it was changed to on this check. On one that was taken off, or
  put on another check, it is refused with the same words.

Until 2026-12-29 the hub took the void and refused the line. Two General Tso's with the kitchen, the chicken
86'd, one of the two taken off with a manager's PIN: both left the check, a VOID for two printed, and the one
on the table could not be rung in again, sold out as it was. The screen said "1 not added". A change to a
sold-out choice did the same to a dish the kitchen did not have yet, with nobody asked. After an outage a dish
whose first change was refused stood on the check beside its second. Two screens that each changed one dish had
both on the check: two of it to pay, and two for the kitchen to cook. And a dish that a manager took off came
back, and went to the kitchen again, when somebody whose box was still open on it tapped Update.

`backend/tests/orders/test_fewer_of_a_dish_that_is_gone.py`, `test_a_dish_changed_twice.py` and
`test_a_dish_at_two_screens.py`; the rules are in `backend/src/pos/orders/changes.py` (`both_or_neither`, and
`NeverCame` for what the hub remembers: the newest 2,000, in memory) and in `left_ops` of `pos/orders/moves.py`
(`changed_meanwhile`, `taken_off`, `moved_away`, `not_arrived`). The price is `_replaced` in `pos/api/ops.py`. A
call whose answer was lost is sent again, and what the hub refused in it is judged a second time: where a later
step of that very call has changed the dish or taken it off, the word is `overtaken`, since no other screen did it.

## More of a dish the kitchen has

One Tsingtao on table A4 is at the bar. Make it three on the order screen, and the app rings in two more
beside it, which wait for a send. The check charges three, and the bar has a ticket for one and gets a
ticket for two.

That was so only on a screen that knew the beer was sent. Amy opens A4 and sees one beer that nobody has
sent. Ben sends it. Amy, whose screen has not drawn that yet or whose handheld was out of reach, makes it
three, and to her screen that is still a change to a dish the kitchen has not seen. The hub wrote it down as
it came: the check charged three, the ticket had said one, and nothing printed for the other two (the shift
test of 2026-12-25).

Now the hub reads her number the way her screen would have sent it had it known.

- **The beer that was sent stays as it is, and the other two are a dish rung in**, by Amy: the same choices,
  the same note, on the same seat, under the same course and on the same check of a split table. They wait to
  be sent, and Amy's screen shows them so from the moment it knows that the first one was sent.
- **They are judged like any dish rung in.** The menu says whether the dish is still sold and what it costs
  now, and they come off the number left of a counted dish. Refused, nothing of them is on the check, and the
  screen says why.
- **A number is always the whole one.** Three taps on the plus of one beer say two, three and four: that is
  four beers. Taken back to three, one of those that wait comes off. What another screen rang in beside the
  beer meanwhile counts too: where Ben has added two himself, Amy's three is three, not five.
- **Fewer than the kitchen has** is a void, and is refused as before (`sent_fewer`).
- **Rung in before the send and arriving after it**, from a handheld that was out of reach: the two count as
  sent with that send, as they would have been in time, and their ticket prints as they arrive.
- **On a check that was closed meanwhile** they open it again, like any dish that lands on it (the next
  section).

For developers: `backend/src/pos/orders/more.py`. `more_ops` turns such a `set_line` into an `add_line` under
the operation's own id and stamp, before the rules that judge a dish rung in, and names the dish it is more of
in `more_of`. The app says `more_of` too of the extra ones it rings in itself (`apps/pos_app/lib/line_ops.dart`).
An app from before that says nothing, so there Amy's three would come on top of Ben's two. An order's answer
names it too (`more_of` of a line): a screen lays the steps it has just sent over what it read (`withLocalOps`,
`lib/local_order.dart`), and reads such a number the way the hub does (`_asMany`), so that the two that wait are
not counted once more on top of the three it asked for. Both sides are held to the same examples (`more` in
`backend/tests/contract/golden.json`). Whether the kitchen has the dish is asked under the lock every `fire`
takes, like a void. A dish the hub wrote itself (an online order's) has no choices of the menu's: more of it
is refused (`no_request`), on a screen that knew and on one that did not.
`backend/tests/orders/test_more_of_a_sent_dish.py`.

## A closed check that takes a dish

Amy takes the money and closes table A4. Ben still has A4's check on his screen, or his handheld was out of
reach of the hub, and rings in a dessert and sends it. The hub takes the dessert, as it takes everything a
screen did, and the kitchen cooks it. Until 2026-12-25 the check then stayed closed with the dessert on it
and money owed: on no floor map, in no list of open checks, and nobody was told (the shift test of that
day).

Now **the hub opens the check again by itself.** The owner chose this on 2026-12-25 over refusing the
dish. The check is back on the floor map and among the open checks, showing what is owed. The kitchen has
its ticket, and no dish is lost. No manager is asked: nobody chose to open the check, a dish landed on it.

- **What opens it:** a dish rung in, a dish brought over from another check, more of a dish, a send that
  reaches the kitchen, a charge, a discount taken off.
- **What does not:** a payment (the check is paid further and stays closed), a discount, a dish taken off
  or voided, fewer of a dish, a charge taken off, a note, the guests, an allergy, a kitchen screen's
  "made", a send that sends nothing, a step the hub already has. These are stored as before.
- **Nor what is gone again when it arrives.** A handheld out of reach on which a dish was rung in by
  mistake and taken off again, or two of a dish made three and then two again, sends all of it at once
  when it is back. It is stored, nothing of it is on the check, and the check stays closed: a paid table
  does not come back onto the floor map with nothing owed. What is still on the check of such a batch
  opens it, and the check's history names that dish.
- **A voided check** takes no dish at all, as before, and is never opened.
- **A check that was closed on an earlier day stays closed** (the next heading).
- **It goes by when the step reaches the hub**, not by the time written on it. A dish rung in on a
  handheld before the close, which reaches the hub after it, opens the check all the same.
- **Whoever closes a check with the dish on it has closed it.** A handheld out of reach on which a dish
  was rung in and the check then closed leaves the check closed when all of that arrives.
- **A close that arrives late** is the same the other way round. The handheld that closed the check was
  the one out of reach, and a dish was rung in meanwhile at another screen, which showed the check open.
  When the close arrives, the check holds a dish its closer could not have seen, and it opens again.
- **A bar tab and a to-go order** open again the same way, and are among the open checks again.
- **A check closed before the hub's clock was put back** opens again too. The hub's step is then stamped
  right after that close and not by its clock, and the log takes it, as it takes a screen's stamp that is
  no later than one it holds (`order-log-integrity.md`, "A stamp ahead of the hub's time").
- **A table that was seated again meanwhile** then has two checks: the new party's, and the one that came
  back. The floor map shows both (`one-tap-one-check.md`), and nothing of the new party's check changes.
- **The day's report** is added up from the checks each time it is read (`day-report.md`). A check opened
  again counts as an open check from then on, and as a closed one when it is closed again. A report that
  was printed before says what was true when it was printed.
- **A guest's points** for the check go while it is open and come back when it is closed again, as for a
  check a manager opened (`points.md`).

### A check of an earlier day stays closed

A handheld was switched off on Thursday with a roll for table A4 not sent, and somebody switches it on again
on Sunday. Thursday's check used to come back onto Sunday's floor map, at a table where another party sits,
and the kitchen had a ticket for guests who went home on Thursday. Now:

- **The roll is on Thursday's check**, as everything a screen did is, and the check stays closed. It is on no
  floor map and in no list of open checks.
- **Thursday's report shows what is owed for it**, among the checks closed and not paid in full
  (`day-report.md`).
- **Nothing of it is cooked.** No ticket prints for a check that was closed on an earlier day, and none stands
  on the kitchen's screens or the pass. So the screens of an evening without a hub, which send it all the next
  morning, print no heap of tickets for food that was eaten either. What was not closed yet prints, headed
  LATE, as before.
- **The screen that sent it says so**, in the line that stays until somebody dismisses it: "Table A4: this
  check was closed on Thursday, January 14, and stays closed. What was added is on it and in that day's
  report. Nothing went to the kitchen."
- **A manager opens it** like any closed check, to take the roll off or the money for it.
- **A day ends at four in the morning**, as in the reports: a check closed at ten to twelve that takes a dish
  at ten past opens again.
- **An order for today or a day to come** opens again however long ago somebody closed it: the kitchen has not
  made it yet.
- **A check the hub still held open** is another thing: there it is the close that comes days late, and a dish
  rung in since keeps the check open, as above.

This way round is the recommendation of the shift test of 2026-12-25, and it is a choice: `over` in
`backend/src/pos/orders/closed.py` is the one place that says which checks are done with.

### What says so

The check's history says it: "Reopened the check", by **Hub**, at the moment the dish arrived
(`check-history.md`). The answer to the screen that sent the dish says it too (`reopened`, below), and
that screen reads the check again as it does after every step it sent, so it shows the check open. It says
so in a line that stays until somebody dismisses it: "Table A4: this check was already closed. It is open
again, with what is owed." (`outbox.md`, "A check that opened again").

Two steps for one check that reach the hub in the same instant, the close and the dish, or two dishes, are
taken one after the other. So the dish is either on the check when the close is judged, or lands on a
closed check and opens it; and two dishes open it once.

Not covered:

- A close tapped on a screen that had not yet drawn a dish rung in a moment before at another screen, where
  the app on that screen is from before 2026-12-27. Its close is written after the dish, and reads to the
  hub like the close of a person who saw the dish: the check is closed with the dish on it. A newer app's
  close says what its screen showed, and the check stays open (the next section).
- A detail that changes what a closed check comes to without putting a dish or a charge on it: a
  delivery fee picked, a tax exemption taken off. The check stays closed.
- What the hub closes by itself (a delivery Shipday says was delivered).

For developers: `backend/src/pos/orders/closed.py`. `reopen_ops` asks, for a batch that could put
something on a check, whether the hub holds that check closed, and adds a `reopen` of the hub's own to the
batch: `device` is `hub`, `by` is `Hub`, and `after` says the step it came after (`op_id`, `what`, `by`,
`by_id`, `device`, and the `dish` and `qty` of a dish). It is stamped by the hub's clock and after every
`close` the check holds, so every replay opens the check there, on this hub after a restart and on a hub
that takes over. The replay is not changed, and only the hub writes `after`: from a screen it is dropped.
`closing` is the lock held from that question until the batch is stored. `POST /orders/{id}/ops` answers
`reopened` when it happened, a list of `{order_id, op_id, after, message}`, and `stays_closed` for a check of
an earlier day, a list of `{order_id, after, message}`; neither key is there otherwise. `PrintService.on_ops`
asks `over` too. `backend/tests/orders/test_closed_check_reopens.py`, `apps/pos_app/test/opened_again_test.dart`.

## Closing a check with money owed

**Close** was one tap for anybody, whatever the check still owed. The check left the floor map, nobody was
told, and only the day's report counted it that night as closed and not paid in full. The shift test of
2026-12-25 found the everyday way there. Ben's dessert for A4 reaches the hub, and Amy, whose screen has
not drawn it yet, taps Close: of 60 such moments 28 left a dish unpaid. And a table could not be marked as
paid at all, because **Pay** stands on to-go orders only (`counter-mode.md`).

The owner chose on 2026-12-27 that such a check takes **a manager's PIN**. For the PIN to be asked only
where nobody paid, Close asks first how the check was paid.

### On the order screen

- **A check that owes nothing** closes at the tap, with nothing asked, as before.
- **One that owes money** opens a box: "Due $45.01", "How was it paid?" and three buttons. None is lit to
  start with. A table mostly pays at the card machine, and a box that began at Cash would write cash into
  the day's money for every hasty tap.
  - **Cash**: exact, the next bill up, or a typed amount, with the change worked out. **Pay** writes the
    payment on the check, closes it and says the change once more.
  - **Paid elsewhere**: the card machine, or anything else that is not this drawer, with a note if you
    like.
  - **Not paid**: pick why, then **Ask a manager**, and the manager types their PIN. The box that asks
    for it says what it is for: "Closing with $45.01 owed (Left without paying) needs a manager."
- **A part of it.** Type less into **Amount taken now** and that much is taken; the check stays open for
  the rest, and the box says so before you tap ("$25.01 due: the check stays open"). A table that pays
  half in cash and half by card is two taps on Close.
- **A table that pays on several checks** lists them first. Each guest pays their own, one after the other, and
  the last one closes the table (`split.md`, "Paying").
- **Cancel**, here or at the PIN, leaves the check as it was.
- **Tapped twice, it asks once**, and the button that takes the place of Close takes no tap with it. The box
  comes after 0.15 seconds at the latest: where the hub is slower than that, its reasons are those this
  device read before (`a-second-tap.md`).

A dish on the house is no unpaid check: take it off with a comp (`discounts.md`), and the check that owes
nothing after it closes at the tap. **Pays later** keeps no account. The check is in that day's report as
closed and not paid in full; when the money comes, a manager opens it again and Close takes the payment.

### What is asked nothing

- **A to-go order that was handed over.** It was asked for its money as it left, and "Not now" there means
  it is paid later (`counter-mode.md`). One still on the shelf is asked about like a table.
- **A check whose dishes all went to another one**, when two tables are made one or a tab sits down
  (`moves.md`, `bar-tabs.md`): what is owed is owed there.
- **An app that is not rebuilt yet.** It closes with one tap as it always did, because it has nowhere to
  say that a table paid. Turned away, it could close no table between the hub's update and its own
  rebuild. So on such a screen a check with money owed still closes, and the day's report lists it.

### The hub decides, not the screen

- **It goes by what it holds.** The app says with the close what its screen showed. Where the hub knows of
  a dish that screen had not drawn yet, the check stays open and the screen says "$8.56 is still owed on
  this check. Take the payment, or close it with a manager's PIN." The payment that came with the close is
  kept, the dish shows, and Close asks about the rest.
- **What it judges and what it stores are one step.** A dish and a close that arrive in the same instant
  are taken one after the other: the dish is on the check when the close is judged, or it lands on a closed
  check and opens it again (the section before this one).
- **A manager is asked even where servers void on their own word** ("A manager approves each void", off).
  That switch is about dishes, and the owner's choice was about this by itself. Whoever holds the power
  "Approve a void" counts as a manager here (`roles.md`).

**With no hub or cloud answering**, a check that was paid closes as ever: the payment and the close wait on
the device and go when a hub is back. If a dish came from another screen meanwhile, the hub keeps the check
open with the payment on it, and the device says what was not done (`outbox.md`). A check nobody paid has
to wait, since nobody can check a PIN, and the box says so. So does one this device never read, whose sum
nobody can say: it stays open, and the screen says why (`through-an-outage.md`, "A sum that is not known").

### Where it shows

- **The check's history**: "Closed the check with $45.01 owed", the reason under it, who closed it and
  "approved by Mike" (`check-history.md`).
- **The day's report**, under **Still open**: a check closed and not paid in full says its reason and who
  approved it. One with neither was a to-go order handed over to be paid later, or was closed by an app
  from before this (`day-report.md`).
- **Money taken** in the same report counts what a table paid like any payment. So the cash that should be
  in the drawer, and what went through the card machine, are there for the tables too.

### Not in this

- Charging a card. "Paid elsewhere" writes down what the card machine took.
- What the hub closes by itself (a delivery Shipday says was delivered).

### For developers

- The hub: `backend/src/pos/orders/unpaid.py` (`unpaid_ops`, called for every batch after the closing
  charges are written in; `closed_with` reads it back for the history and the report). A `close` says
  `nothing_due: true`, what the screen showed when Close was tapped, a payment in the same batch counted.
  Or it says `reason`, the id of one of `unpaid_reasons`, and `approval`, a token from `POST /approvals`
  with purpose `void` for that check. A close with any of the three is held to the rule; one with none of
  them is taken as it comes.
- What the log holds of it: `owed`, `reason`, `reason_name` and `approved_by`, all written by the hub and
  only where money was owed. `nothing_due` and the token are never stored (`operations.md`).
- A close the rule turns away is left out and answered as `invalid_close` with the problem
  `needs_approval` or `unknown_reason` and a sentence that names the amount. The rest of its batch is kept.
- The app: `lib/screens/order/closing.dart` (what a tap on Close asks), `PayDialog` with `unpaid`
  (`lib/screens/pay_dialog.dart`), `closeOp` (`lib/order_ops.dart`), `VoidRules.unpaidReasons`
  (`lib/voids.dart`: null on a hub from before this, which closes a check as it always did),
  `lib/screens/void_rules_dialog.dart`.
- Tests: `backend/tests/orders/test_unpaid_close.py`, `apps/pos_app/test/close_check_test.dart`.

## A check that is paid already

Two people can take the money for one table. Amy closes A4 as paid in cash, and Ben, whose screen shows A4
as it was for a moment more, writes the same $6.96 down again. The hub took both until December 2026 (the
shift test of 2026-12-25): the check read as paid twice, **Money taken** counted twice what was in the
drawer, and both screens said it was done.

**A check that owes nothing takes no more money.** The hub refuses the second payment and Ben's screen says
so: "Not added to Table A4: This check is paid already: $6.96 in cash, taken by Amy." It names the payment
that was written down last, so whoever is holding the other money knows whom to ask. The rest of what his
screen sent is kept: a close that came with it finds the check closed, and a to-go order still goes to the
kitchen.

**One of the checks a table is split into** (`split.md`, "Paying") is held to the same while the table still
owes for the others: "Check 2 is paid already: $15.00 in cash, taken by Amy." That goes by the money that names
the check. What somebody wrote down for the table as a whole fills its first checks and makes room when one of
those is paid by itself.

**The change box says it too.** It comes at the tap on Pay and waits for no hub. When the hub says that the
check was paid already, "Change $13.04" turns into **"Give back $20.00"**, with the hub's words under it: the
guest has paid Amy, so all of it goes back. The box stands still as its words change (`nothing-shifts.md`).
Its **Done** is the word of somebody who read it: the line at the foot of the screen that says the same goes
with it, and so does the cloud's red mark. A tap beside the box leaves both.

**The hub still takes** the money that was really handed over:

- **What was taken while no hub answered.** The guest may have paid two people, and what each of them wrote
  down is all there is to say so.
- **More than is left, where something is owed**: a dish went to another table as the money was taken, or
  each of two people took a part.
- **A payment on a check it cannot reckon**: a dish on it has no price yet.

### A check paid over

So a check can still have more paid on it than it comes to. The common way there is a dish that comes off
after the guest has paid. Its foot read "Due 0.00", like that of any paid check, and the day's report said
"Paid over $10.00" and not on which check, so nobody could find whose money it was.

- **The check** says **"Paid over"** and how much, in red, where it says what is due (since December 2026).
- **The day's report** names each such check with how much, under **Still open**, whether it is open or
  closed, on the screen and on paper; a tap opens its history (`day-report.md`). **Today** says how many
  there are and points to it (`today.md`).

Nothing gives the money back by itself, and there is no refund to write down yet: payments at the table are
parked. The check stays on the list, so the line says what happened that night.

### For developers

- The hub: `backend/src/pos/orders/paid_once.py` (`paid_ops`), called inside `closing` in
  `backend/src/pos/api/ops.py`. A batch with a `pay` holds that lock from reading what is owed until the
  batch is stored, so two screens in the same instant are judged one after the other. The operations before a
  payment in its batch count.
- It is answered as `invalid_payment` with the problem `paid_already`, or `nothing_owed` where nobody paid
  and the check comes to nothing. A `payment_id` the check holds is that payment sent again.
- The app: `showChange` in `lib/screens/change_box.dart`, wherever cash is taken. It listens to the
  outbox's `notAdded` for its own `payment_id` (`paymentNotAdded` in `lib/not_added.dart`).
- Paid over: `paid_over` in `backend/src/pos/orders/day.py`, `Check.over` in `lib/menu.dart` (worked out on
  the screen from what the check comes to and what was paid, so it is there while no hub answers too).
- Tests: `backend/tests/orders/test_paid_once.py`, `apps/pos_app/test/change_box_test.dart`,
  `apps/pos_app/test/paid_over_test.dart`.
