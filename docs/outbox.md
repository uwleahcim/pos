# What a screen has taken and not yet sent

Every tap that changes a check (a dish, a send to the kitchen, a cash payment) is written on the screen
first and sent to a hub after. The list of what is waiting is the outbox. Its one promise: **nothing a
person rang in is thrown away without a hub saying so.**

## What leaves the list

- **What a hub took.** It is on the check from then on.
- **What a hub refused by one of its own rules**, with a 202 that names the line and the reason ("the
  check is closed"). The screen says "Not added to Table A1: ..." at once, and it stays on a list in the
  status card until somebody has read it (see "What a hub did not add").
- **What a hub says it can never take, of the step itself**: a kind of step it does not know (a hub older
  than the app), a body it cannot read, one step too big for any call. That is **set aside**, on the
  screen's disk, with the reason. It blocks nothing behind it, and it is kept.

Nothing else. In particular, these leave everything waiting, and the hub is asked again by itself:

| The answer | What the screen does |
| --- | --- |
| No answer, or 500 and up | Asks again every 3 seconds, as long as it takes |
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
voided or closed at another screen meanwhile (audit of 2026-12-24, part 3). Now:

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
  of it. A line that is about something else is left alone.
- **A table that turned out to have a check** (`docs/one-tap-one-check.md`) is not listed where its screen
  shows that check instead: nothing was lost there.

Nothing is sent again from this list. A rule that said no says no again; what the server does about it
(ring the dishes on another check, tell the table) is theirs. On the device it is the file
`outbox_not_added.log`, a line a step as it was rung in, with `refused` (`at_ms`, `reason`) and `check`.

Not done: no **Dismiss all** (each check is read by itself); the list does not say who rang the step in,
though the step carries it; a kitchen screen has no cloud, so there the line is said when the device
next shows a screen that has one (the newest 500 wait for that, no more).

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
  and is there once.
- The audit photos are a file each. A list of them is replaced by writing the new files first and removing
  the old ones after; cut short, each photo is still there once.
- A saved read is written beside the copy it replaces, put on the disk, then moved over it: a power cut
  leaves the old copy or the new one, whole.

## For whoever changes this

- `apps/pos_app/lib/outbox.dart`: `Outbox._flush` holds the whole decision, in the order of the table
  above; `_ofTheOperations` is the only way into the pile. `Hlc.after`, `Hlc.backTo` and `_stampAgain` are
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
- A closed outbox does nothing more when an answer comes (`_disposed` after every wait).
- A hub whose order log takes no write just now answers a step 503 `not_written` within a few thousandths
  of a second (`docs/hub-reliability.md`, "A write that is held up"). To the outbox that is a 5xx like any
  other: everything stays, and it asks again every 3 seconds. The transport takes it for a hub that is
  away until the next read is answered (`PosTransport._send`); it has no word of its own for it.
- What a rule refused: `Outbox.notAdded`, `dismiss`, `takeNews` and `_checkOf` (which names the check from
  the answers the transport holds, then from the steps of this device); the words are
  `lib/not_added.dart`, which trusts no shape, since it reads a file; the rows and the line are
  `lib/screens/status_bar.dart`. A refusal is written to its file before the step leaves the queue's, and
  a step found in both at a start is waiting, and only that.
- Tests: `test/outbox_keeps_test.dart` (a hub that answers as the real one does), `test/outbox_test.dart`,
  `test/not_added_test.dart`.
- The hub side is `POST /orders/{id}/ops` in `backend/src/pos/api/ops.py`. It asks for no sign-in yet
  (`docs/security.md`). The screen now keeps what a 401 leaves, so that can be decided on its own.
