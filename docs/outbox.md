# What a screen has taken and not yet sent

Every tap that changes a check (a dish, a send to the kitchen, a cash payment) is written on the screen
first and sent to a hub after. The list of what is waiting is the outbox. Its one promise: **nothing a
person rang in is thrown away without a hub saying so.**

## What leaves the list

- **What a hub took.** It is on the check from then on.
- **What a hub refused by one of its own rules**, with a 202 that names the line and the reason ("This
  check was voided"). The screen says "Not added to Table A1: ..." at once, and it stays on a list in the
  status card until somebody has read it (see "What a hub did not add").
- **What a hub says it can never take, of the step itself**: a kind of step it does not know (a hub older
  than the app), a body it cannot read, one step too big for any call. That is **set aside**, on the
  screen's disk, with the reason. It blocks nothing behind it, and it is kept.

Nothing else. In particular, these leave everything waiting, and the hub is asked again by itself:

| The answer | What the screen does |
| --- | --- |
| No answer, or a door's 502, 503 or 504 | Asks again every 3 seconds, as long as it takes |
| 503 `not_written`: the hub is there and answers what is read, but writes nothing down just now | Keeps everything; asks again every 3 seconds; the top bar stays, the status card says why |
| 500 from a hub that is there (it answers its health) | Only that check waits and the others go; asked again after 3 seconds, twice, then every 30 (see "A check the hub fails on") |
| 401, 403, 404, 408, 409, 429, a page that is not the hub's | Keeps everything; asks again after 5, 10, 20, 40, then every 60 seconds; the status card says why |
| 422 `clock_drift` (stamped ahead of the hub's clock) | Stamps them again by the hub's clock, in the same order, and sends at once |
| 413 `too_many` | The same steps in smaller calls |

A status alone never sets anything aside. A proxy, a sign-in page or another machine at the hub's address
answer 4xx too, so the screen only believes a refusal written the way the hub's API writes it.

## The little cloud on a line of the check

A dish that was just rung in, or whose count or place was just changed, shows the change at once, with a
small cloud at the left of its count. The cloud says one thing: **this change has not reached a hub yet.**
It goes the moment a hub answers that it took the change. With no hub in reach it stays, for as long as the
change waits, and goes when a hub takes it. Its place is kept on every line from the start, so nothing
moves when it comes or goes (`docs/nothing-shifts.md`).

It waits for nothing else. Until 2026-12-01 it stayed until the screen had read the check again after the
answer, and a line whose count or place had changed could keep it for half a minute although the hub had
the change (see "For whoever changes this").

## What a dish costs

A step that adds a dish has beside it what this device knew of the dish as it was rung in: the price of one,
its choices with what each adds, the class it is taxed as, its Chinese name. The check on the screen goes by
that until a hub has priced the dish, whichever screen of this device shows it, and also after the app was
closed and opened again (`through-an-outage.md`, "What is rung in keeps its price").

It is not sent. The hub prices every dish itself, from its own menu, and a screen has no say in it. It goes
with the step: once a read shows the dish as the hub has it, nothing of it is kept.

## The clock

Steps are stamped by the **hub's** clock as the screen last heard it (every answer carries the time), not
by the device's own. A hub refuses a stamp more than five minutes ahead of its time: a tablet whose clock
was set a day ahead used to lose every order it took.

- A screen that took orders with no hub at all cannot have heard the time. When the hub then finds the
  stamps ahead, the screen stamps them again from the first one named: the same steps, in the same order,
  each still after everything the hub already took from this screen and everything waiting ahead of it.
  A hub that already took a step under its first stamp keeps that one (it knows a step by its id).
- If the hub still finds them ahead (its answers carry no time), they wait and are asked again. A wrong
  clock never sets an order aside.
- When it is the hub's clock that went back (it was put right, or the screen moved to a backup hub whose
  clock is behind), the screen's stamps are ahead of it and stay so: a stamp never goes back. The hub
  takes them all the same, since its log already holds a stamp as late
  ([order-log-integrity.md](order-log-integrity.md), "A stamp ahead of the hub's time"). What was rung in
  before the screen heard the new time is refused once, stamped again and sent at once.
- After a restart, what is rung in next is stamped after everything still waiting from before, whatever the
  clock says by then.

## What was set aside

The status card (the cloud icon) shows a row only when there is something: "3 the hub did not take, kept
here", the reason, and **Try again**. Try again puts them back at the front of the list, as they were rung
in, and sends. What a hub refuses once more is set aside once more. Putting them back and sending are one
turn, like any send: a tap rung in at the same moment waits for it, and goes with it.

- The usual cause is a hub older than the app. Update the hub (`sudo hubctl update`), then tap Try again.
- The pile holds the last 2,000 steps; older ones go first.
- The cloud icon keeps its red mark for as long as the pile holds anything, after a restart too.
- A step found both waiting and in the pile when the app starts (the app closed in the middle of Try again)
  is waiting, and is taken out of the pile's file then: sent and taken, it does not come back.
- On the device it is the file `outbox_refused.log`, beside `outbox.log`, in the app's support folder. Each
  line is the step as it was rung in, with `refused`: when (`at_ms`), the answer's status and the reason.

## What a hub did not add

A step a hub refused by one of its rules never joins the check. Until 2026-12-24 the screen said so in one
line, "Not added: " and a reason: of the first step of the answer only, of no check, and nowhere once the
line was gone or the app had been closed. After an outage that was an evening's taps on a check somebody
voided at another screen meanwhile (audit of 2026-12-24, part 3). Now:

- **Every refused step is kept**, each with the hub's own reason and what this device knew of the check
  then (its table, its number, whose it is): on the screen's disk, the newest 500, across restarts.
- **The status card lists them a row a check**: "Not added to Table A1", then what was not added and why
  ("Hot tea, 2 × Egg roll. This check was voided: nothing more goes on it."), and **Dismiss**. A dish is
  named, a payment is named with its amount, the rest by what it was ("the send to the kitchen", "a
  discount"). Steps refused for different reasons are a line each. A check the device knew nothing of is
  listed all the same, as "Not added".
- **The cloud keeps its red mark** for as long as the list holds anything, after a restart too. Dismiss
  takes one check's row away; the mark goes with the last.
- **One line says it as it happens**, at the foot of the screen, and stays until its button is tapped. One
  refused step is said whole, with **Dismiss**, which takes it off the list. More than one is a number
  ("3 not added, on 2 checks") with **Show**, which opens the card. The line waits until nothing is
  waiting to be sent, so a queue that drains after an outage is one line and not one a check.
- **It is said once.** A check open over the list of checks used to say every refusal twice, one line
  behind the other, since both screens have the cloud. Now it is news once: the first cloud that hears of
  it says it, and the other finds none left. What was refused with no such screen up (the PIN pad, while
  what waited went) is said by the first that comes up.
- **A tap on the cloud takes the line away**, whichever screen's cloud it is: the card that opens says all
  of it. A line that is about something else is left alone. The line goes as well once all it says was
  dismissed in another place: Done in the box that says what goes back to a guest (`voids.md`, "A check that
  is paid already").
- **A table that turned out to have a check** (`docs/one-tap-one-check.md`) is not listed where its screen
  shows that check instead: nothing was lost there.

A check that was **closed** at another screen meanwhile refuses nothing. What happens there is the next
section.

Nothing is sent again from this list. A rule that said no says no again; what the server does about it
(ring the dishes on another check, tell the table) is theirs. On the device it is the file
`outbox_not_added.log`, a line a step as it was rung in, with `refused` (`at_ms`, `reason`) and `check`.

Not done: no **Dismiss all** (each check is read by itself); the list does not say who rang the step in,
though the step carries it; a kitchen screen has no cloud, so there the line is said when the device
next shows a screen that has one (the newest 500 wait for that, no more).

## A check that opened again

What is rung in on a check that was closed at another screen meanwhile lands on it, the kitchen gets its
ticket, and the hub opens the check again by itself (`voids.md`, "A closed check that takes a dish"). It is
back on the floor map, with what is owed.

The screen that sent the dish says so in the same line that says what was not added, with the check's name
and the hub's words:

> Table A4: this check was already closed. It is open again, with what is owed.

- **It stays until Dismiss is tapped.** The guest has paid and may be putting their coat on, and there is a
  dessert to pay for. Whoever sent it is the one who can say so in time.
- **The screen whose close came late says it too**, in other words: "Table A4: something was added at another
  screen meanwhile. This check is open again, with what is owed."
- **Several at once**, after an outage, are one line: "2 checks were closed and are open again, with what is
  owed: Table A4, #12 Linda".
- **A dish whose box is open just then goes on it all the same.** The check closes at another screen, the menu
  under the box gives way to "This check is closed. Reopen it to add items.", and the box stays: nothing
  closes by itself under a finger. Add puts the dish on the check as it did a moment before, and the line above
  says that the check is open again. 86 in that box opens the dish's board. (Until 2026-12-27 both did nothing:
  the dish somebody had just picked the choices of was on no check, and nobody was told.
  `test/menu_gone_test.dart`.) So does a round of drinks whose list is up just then (`round-again.md`).
- **Nothing is kept of it.** It is no refusal, so the cloud gets no mark and the status card no row: the check
  is among the open checks, and its history says when it opened and after what.
- **A check of an earlier day stays closed**, and the line says that: "Table A4: this check was closed on
  Thursday, January 14, and stays closed. What was added is on it and in that day's report. Nothing went to the
  kitchen." Several of them: "2 checks were closed on an earlier day and stay closed: Table A4, #12 Linda. What
  was added is on them, and nothing went to the kitchen" (`voids.md`, "A check of an earlier day stays closed").

The hub has said it in its answer since 2026-12-25 (`reopened`, in `voids.md`), and the app read past it: an
app that was not rebuilt since shows the check open and says nothing.

(`AppendResult.reopened` and `staysClosed` in `lib/api/order.dart`; `newsWords` in `lib/not_added.dart`;
`test/opened_again_test.dart`.)

## A check the hub fails on

A hub can be there, answer everything else, and fail on the steps of one check: it answers 500 for them, a
fault of its own on that one order. Until 2026-12-25 the screen sent that check again every 3 seconds for
ever and sent nothing else. Every table rung in after it waited behind it, the cloud stayed green, and no
word was said (shift test of 2026-12-25, finding 4). Now:

- **The other checks go**, in the same turn. Measured on made-up data, three checks waiting and the hub
  failing on the first: after 20 seconds the hub had 0 of the 4 steps of the other two before, and has
  all 4 now.
- **Its own steps stay where they are, in the order they were rung in.** Nothing of it is sent out of
  order, nothing is thrown away, and what is rung in on it meanwhile waits behind it.
- **It is tried again by itself**, after 3 seconds, twice. A hub that failed once often takes the same
  steps at the next try, and then nothing is said at all.
- **After the third failure in a row it is held back, and said.** The status card gets a row, "Not sent
  yet: Table A1", with what waits and why ("Opening the check, Hot tea. The hub could not take them. It is
  asked again every half minute.") and **Try again**. The cloud gets its red mark. One line says it at the
  foot of the screen, the way a step a hub did not add is said: "Table A1 is not sent yet: the hub could
  not take it", with **Show**. The row above counts only what is on its way, and reads "Everything else is
  sent" when nothing but held checks waits. The card of what still works says that the kitchen has not got it
  and is to be told by hand (`offline-runbook.md`, "Something rung in here is not on the hub yet").
- **From then on the hub is asked every 30 seconds**, and at a tap on Try again. Before, the check was
  sent 20 times a minute for ever; now 3 times in the first 6 seconds, then twice a minute. The moment the
  hub takes it, the row and the mark go by themselves.
- **The top bar stays as it is.** The hub is answering, so nothing says "The hub is not answering", and
  nothing rung in meanwhile is written down as taken offline.
- **A dish on its way between two checks waits with them.** A move is two steps, one on each check, and
  the hub refuses the second while the first has not arrived. So a step that passes a dish to or from a
  check that is held back waits too, with what is behind it on its own check. That check has a row as
  well: "A dish moved. It waits for Table B4: a dish goes between the two." Its Try again asks for the
  check it waits for.
- **The hub has to be there.** That is: it answered 500 itself (502, 503 and 504 are its door speaking for
  a hub that is not there), and it answers its health when the screen asks right after. A hub that fails
  and does not answer its health is an outage like any other: everything waits in order, the bar says so,
  and nothing is held back.

A hub knows a step by its id, so a hub that kept the steps and failed only on the answer takes each once
when they are sent again.

Not done: the count of tries is not kept across a restart (a check that was held back is tried three
times again, 3 seconds apart, before it is said again); an answer under 500 that is not about the steps
(sign in again, too many requests) still holds every check, as the table says; checks still go one call
at a time.

## What could not be read back

The list of what waits is a file on the screen's disk (`outbox.log`), and a disk can damage it: a byte
goes bad, a line is half written when the power goes. Until 2026-12-25 one record that still read as a
record but was no step any more (its `order_id` read `order_ie`) stopped the screen from sending anything,
for good, on an error of the program's own. And a line that could not be read at all (a block of zeroes, a
last line cut short) was dropped at the next start without a word, a dish and its send to the kitchen
with it (shift test of 2026-12-25, finding 7). Now:

- **It is kept.** Whatever the file holds that is no step (a record without a text `op_id`, `order_id`,
  `kind` and `hlc`, or whose `data` is no object; a line that is no record; a last line cut short) is
  moved, as the text it was, into the file of what was set aside (`outbox_refused.log`), with when and
  why. The app never deletes it.
- **What is behind it goes.** The steps that can be read are sent as always, in their order.
- **It is said.** The cloud gets its red mark, one line says "1 could not be read back from this screen"
  with **Show**, and the status card has a row: "1 could not be read back, kept here", then "This screen's
  disk damaged what it had written down, so it was not sent: Hot tea. Ring it in again where a check is
  short." It names what can still be made out (a dish, a payment with its amount), and the check where
  the record still says which and the screen knows it ("Hot tea on Table A1").
- **Dismiss** takes the row and the mark away once somebody has read it. The text stays in the file,
  marked as read, and is not said again after a restart.
- **It is never sent.** Try again on the pile leaves it where it is.
- **One bad byte costs one tap, not the list.** When the file is written out anew (at a start, and after
  every 500 steps that left) every step is a line of its own. Before, the whole list was one line.

Not done: the app does not mend the record or guess what it was. Somebody looks at the check and rings in
what is missing. The files of the pile and of what was not added are read as before: a line of those that
cannot be read is left out (nothing in them waits to be sent).

## A lost call, a slow road

Two things used to count as an outage that are none (shift test of 2026-12-25, findings 5 and 6).

**One lost call.** On patchy Wi-Fi a call is lost now and then and the next one goes through. Every lost
call used to turn the top bar to "The hub is not answering", the next answer turned it back, and every
dish rung in while it happened to be red was written down as taken offline: the kitchen ticket is headed
"taken ... offline" and the check's history says so. Now the bar turns at the **second** call in a row
that nothing answered.

| Ten minutes, one answer in three lost, a dish every 2 seconds (300 dishes, made-up data) | Before | Now |
| --- | --- | --- |
| Times the bar changed, the screen only sending | 186 | 50 |
| Dishes written down as taken offline | 137 of 300 | 44 of 300 |
| Times the bar changed, the screen also reading every 5 seconds | 222 | 50 |
| Dishes written down as taken offline | 94 of 300 | 29 of 300 |
| Dishes that arrived, each once | 300 | 300 |

- Calls that were out at the same moment and lost together count as one.
- An answer in time starts the count over.
- A hub that says it is not there is believed at once, as before: a connection that is refused (nothing
  listens at the address), a page that is not the hub's, a door that answers 502, 503 or 504.
- A screen that no hub has answered yet, or that already says "not answering", says so at every call
  that fails, as before.
- The lost call itself still fails for the screen that made it, after the same 2 seconds. A read of which the
  device keeps a copy is asked for once more at once, and the copy is shown only where that one is lost as well
  (since 2026-12-29, `through-an-outage.md`). Only the bar and the "offline" mark wait for the second.

What it costs: a hub that really went silent is said one call later. With something read every 2 seconds
that is 4 seconds after it went (before: 2); with something read every 5 seconds, 7. What is rung in
during those seconds is sent as soon as a hub answers, like everything else, without the "offline" mark.
On Wi-Fi that loses one answer in three, two in a row are still lost often: the bar still turned 50 times
in ten minutes. Waiting for a third would bring that to about 20, and say a silent hub after 6 to 12
seconds (`PosTransport.awayAfter`).

**A slow answer.** The steps of a check are waited for **15 seconds**, where every other call is waited
for 2. Nobody at the screen waits on that call. With 2 seconds, a road slower than that was an outage for
orders although the hub took every call: the hub got the first check's steps again and again, and nothing
else.

| Ten dishes on ten checks, rung in over 45 seconds (made-up data) | Before | Now |
| --- | --- | --- |
| Every call takes 1 second: dishes on the hub after 45 s | 10 | 10 |
| Every call takes 5 seconds: dishes on the hub after 45 s | 1, sent 9 times | 9, each sent once (the tenth a moment later) |
| Every call takes 12 seconds: dishes on the hub after 45 s | 1, sent 8 times | 3 (one call at a time); all 10 later, each sent once |
| A check of 300 steps the hub needs 12 seconds for | sent 58 times in 5 minutes, never done | sent once, done |
| Every call takes 20 seconds | 1 dish, 66 sends in 5 minutes | 1 dish, 19 sends: still an outage for orders |

- **A read keeps its 2 seconds.** A tap on a hub that says nothing shows the saved copy after 2 seconds,
  as before, also while steps are out and waited for.
- **With a backup hub, steps do not sit out the 15 seconds on a hub that says nothing.** As soon as any
  other call has moved the screen to the backup (a read finds that out after its 2 seconds), the steps go
  there too. With nothing else asked meanwhile they go after the 15.
- **An answer that took longer than 2 seconds does not turn the bar back.** A hub that slow is no use to
  the screens, whose reads all run out. So on a road of 5 seconds the bar says "The hub is not answering"
  once and stays so, the screens show their saved copies, and the steps go all the same. The first answer
  in time turns it back.
- An answer lost for good is noticed after 15 seconds and the steps are sent again 3 seconds later
  (before: after 2 and 3). The hub takes each step once.

## A disk that takes no write

A full or read-only disk no longer stops a tap. The step is sent from memory, the status icon shows a red
mark, and the card says "This screen cannot save what it takes ... Keep the app open until everything is
sent." The row goes when a write works again.

The app starts on such a disk too. What was waiting is read from its file and sent; tidying the file (see
"The files") is left for a start when the disk takes writes again.

The same goes for what the screen saves to work without a hub (the menu, the dishes, the floor, the tax
rates: ADR 6). A write the disk refuses costs the saved copy, never the read it was a copy of: the menu a
hub just answered is on the screen all the same, the last copy that was saved stays the one used with no
hub, and the next save is tried as if nothing had happened.

## The files

- `outbox.log`, `outbox_refused.log` and `outbox_not_added.log` are only ever added to: a line for what
  joined, a line for what left. They are written out as the list alone when the app starts and after every
  500 steps that left, so a list that never empties does not grow its file for ever. The list written is
  the one at the moment it was asked for: a step rung in while the disk was busy has a line of its own,
  and is there once. Written out, every step is a line of its own.
- A step that adds a dish has `known` beside its `data`: `unit_price`, `tax_class`, `modifiers`, `item_id`,
  `entry_id` and `zh_name`, each where it was known. It stays on this device. (A build from before 27 December
  2026 that reads such a file sends it along, and a hub reads past it.)
- `outbox_refused.log` also holds what could not be read back from `outbox.log`: a line each, with
  `damaged` (the text as it stood there) and `refused` (`at_ms`, the `reason`, and `read` once somebody
  dismissed it). While `outbox.log` holds such a line it is not tidied at the start: the line leaves it
  only once it is in the other file.
- The audit photos are a file each. A list of them is replaced by writing the new files first and removing
  the old ones after; cut short, each photo is still there once.
- A saved read is written beside the copy it replaces, put on the disk, then moved over it: a power cut
  leaves the old copy or the new one, whole.

## For whoever changes this

- `apps/pos_app/lib/outbox.dart`: `Outbox._turn` (one turn of `_flush`) holds the whole decision, in the
  order of the table above; `_ofTheOperations` is the only way into the pile. `Hlc.after`, `Hlc.backTo` and `_stampAgain` are
  the clock.
- `Outbox(...)` stamps by `PosApi.nowMs` unless told otherwise; `main.dart` says so too.
- Accepted steps are held for the reads that began before they were accepted: at most 500, for at most two
  minutes (`acceptedMost`, `acceptedFor`).
- A held accepted step is laid over a read like a waiting one (`Outbox.localOps`), and it can stay held well
  after the hub has it. The hub tells its feed before it answers the call (`feed.poke()` in `append_ops`),
  so the screen is often reading the check again when the answer comes in. That read began before the
  answer and does not count as showing the step (`Outbox.seen`), and the next read can be the half-minute
  one. So what is laid over is not what is on its way: `Outbox.accepted(orderId)` says how many of an
  order's `localOps` a hub has taken (they come first), and `withLocalOps(..., accepted:)` marks a line or
  a payment `pending` only for the rest. A screen that shows a mark for "not sent yet" passes it.
  Tests: `test/sync_mark_test.dart`.
- What a dish costs: `addAll(..., known:)` takes it by line id, `Outbox.known(orderId)` gives it back for as long
  as the step is one of the order's `localOps`, and `_sent` leaves it out of the call. What is in it is the order
  screen's (`LocalLine` in `lib/local_order.dart`): `_appendAll` hands over what the screen knew of every dish it
  adds, and whatever puts a dish of one check on another what is known of it there (`knownAlong`). A new way to
  put a dish on a check puts what it knows in the order screen's `_local` first, or passes `known`: without it the
  sums are dashes until a hub answers (`Check.summed`). Whatever goes by the money on a check takes
  `check?.withSums` ([through-an-outage.md](through-an-outage.md), "A sum that is not known"). Tests:
  `test/left_in_an_outage_test.dart`, `test/outbox_test.dart`, `test/sums_not_known_test.dart`.
- A closed outbox does nothing more when an answer comes (`_disposed` after every wait).
- A hub whose order log takes no write just now answers a step 503 `not_written` within a few thousandths
  of a second (`docs/hub-reliability.md`, "A write that is held up"): `Refusal.notWritten`. The transport
  hands it on as a refusal and leaves the bar alone (`PosTransport._send`, `stuck`); `Outbox._turn` keeps
  everything, says `Outbox.notWriting` as the `holdup`, and asks again after `soon`.
- What a rule refused: `Outbox.notAdded`, `dismiss`, `takeNews` and `_checkOf` (which names the check from
  the answers the transport holds, then from the steps of this device); the words are
  `lib/not_added.dart`, which trusts no shape, since it reads a file; the rows and the line are
  `lib/screens/status_bar.dart` (`_KeptRow`: the button goes under the words where the row is too narrow for
  both). A refusal is written to its file before the step leaves the queue's, and
  a step found in both at a start is waiting, and only that.
- A check the hub fails on: the transport says so with `ApiException.faulted` (a 500, and the hub answers
  another call or its health, `PosTransport._there`), which is the only way a check is passed over.
  `Outbox._turn` is the turn, `_nextBatch` picks what goes next (it skips a check that is passed over, and
  from a `move_line` or a carried `add_line` on the check at the other end, `_otherCheck`), `_failedOn` and
  `_went` count, `held` lists, `tryAgain` is the tap. The numbers are `asideAfter`, `soon`, `asideRetry`.
  The words are in `lib/not_added.dart` (`notSentTitle`, `notSentWords`, `unreadWords`, `newsWords`).
- What could not be read back: `Outbox.isOperation` says what a step is; `JournalStore(saysUnread: true)`
  hands over the lines it could not read (`SaysUnread.unread`) and leaves its file alone until the outbox
  has written them to the pile's file (`_setUnread`, then `store.replace`); `unreadable` and
  `dismissUnreadable` are the row.
- A lost call, a slow road: `PosTransport.awayAfter` and `_lost` in `_send` (a backend in `gone` said it is
  not there and is believed at once); `stepsTimeout` and `follow:` on `appendOps` (`_whileOn` gives up a
  wait when the screen has moved); `late` is the answer that ends no outage. It goes by the transport's
  `clock`, which a test moves.
- Tests: `test/outbox_keeps_test.dart` (a hub that answers as the real one does), `test/outbox_test.dart`,
  `test/not_added_test.dart`, `test/send_queue_test.dart` (a check the hub fails on, what could not be
  read back), `test/lost_call_test.dart` (a lost call, a slow road).
- The hub side is `POST /orders/{id}/ops` in `backend/src/pos/api/ops.py`. It asks for no sign-in yet
  (`docs/security.md`). The screen now keeps what a 401 leaves, so that can be decided on its own.
