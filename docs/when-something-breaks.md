# When something breaks in the app

The owner, 2026-12-24: "If something does break, break gracefully and fully recover."

A screen of the app is never left blank, frozen, or showing the program's own words as if they were an
answer. This page says what the app shows instead in each case, and what holds it. What a screen does while
no hub answers (orders are taken down and sent later) is in `outbox.md` and `offline-runbook.md`, and what
a check shows meanwhile in `through-an-outage.md`; this page is about the cases nobody wrote a screen for.

## The app cannot start

Before its first screen the app reads this device: its settings, what it saved from the hub, the taps and
audit photos not sent yet. Each of these is a named step with twenty seconds to finish (`lib/start.dart`,
`lib/main.dart`). When one fails or never ends, the app shows:

- **The app could not start. It stopped while** *reading this terminal's settings* (the step, in words).
- **Try again**, which goes on from the step that failed. A step that went well is not done a second time,
  and a step that is still running is waited for, not started over.
- **What the system said**, in small type, for whoever looks after the system.

One step has no Try again: putting together what runs for as long as the app does (the queue of taps, the
printing, the phone). Half of it may be made already, and a second one of any of it would send, print or
ring twice. The screen says **Close the app and open it again.**

Before 2026-12-24 a failure here was a blank window at every start, with nothing to press.

## A part of a screen cannot be drawn

A part that throws while it is drawn shows **This part of the screen could not be shown. Go back and open
it again.** in its own place. The rest of the screen is there and works. Before, a build for the
restaurant showed a bare grey box with no words.

## What went wrong is kept

Everything that goes wrong and that no code caught (a part that could not be drawn, an error in a timer, a
failed start) is kept on the device, the last twenty kinds, each with when it last happened, where, and how
often (`lib/mishaps.dart`). **Settings › Performance › What went wrong** lists them, newest first, with
**Start over**. It is for whoever looks after the system: a picture of that card says what a description
over the phone cannot. Nothing of it leaves the device.

## The hub's address is mistyped

A line in **Settings › Backend addresses** that is no address (two addresses on one line, a note after the
port, a blank in it) is said under the box while it is typed, "Line 2 is not an address", and **Save**
keeps nothing until it is put right. The words are few on purpose: they stand in the room the box's help
has, so nothing under the box moves as they come and go (`nothing-shifts.md`, "Under a box"). A line like
that kept by an older build is left out when the app starts. Before, one such line left a blank window at
every start, because the system refuses to read it.

## The hub answers something the app cannot read

- **No hub answers:** the top bar and every message say **The hub is not answering**, or **No hub address
  is set in Settings** when there is none. What the system said of each address (refused, timed out) is one
  tap away, under **What the system said** in the status details. Before, the raw text was the message.
- **The device's own date or time is wrong:** the hub is there, but its certificate is not good at the
  date the device believes it is, so the device sends nothing and is cut off. Every message, the sign-in
  pad and the cloud's card say **This device's date or time looks wrong**; the card says first to set the
  date and time in the device's own settings (waiting cures nothing, so it does not say to wait ten
  minutes), and **What the system said** names the date and time the device has ("Jan 1, 2001 09:05").
  Before, this was "The hub is not answering" and "Hubs and internet down", and Settings advised
  forgetting the hub's authority, which cures nothing (`tls.md`, "A device with a wrong date"). A list's
  top bar says what it says in any outage: what it shows may be behind.
- **A page answers at the hub's address** (a router's sign-in page, a hotel's network): it is not taken
  for the hub. The next address is asked, and the screen says the hub is not answering.
- **One call is lost on the way** (patchy Wi-Fi): the screen that made it shows its saved copy, and the
  top bar says nothing yet. It says "The hub is not answering" when the next call gets no answer either
  (`outbox.md`, "A lost call, a slow road").
- **The hub writes nothing down for a while** (its order log is held up, while it answers what is read): the
  screens go on, what is rung in waits and is sent again every 3 seconds, and the status card says that the
  hub cannot write anything down just now (`hub-reliability.md`, "A write that is held up").
- **The hub fails on one check** (it answers 500 for that order and answers everything else): the other
  checks are sent, and the status card lists that one as "Not sent yet", with **Try again**
  (`outbox.md`, "A check the hub fails on").
- **The screen's disk damaged what was waiting to be sent:** it is kept, the rest is sent, and the status
  card says what could not be read back (`outbox.md`, "What could not be read back").
- **An answer of another shape than this app knows** (a hub and an app of different versions): the call
  fails with **The hub's answer could not be read**, like any other failed call. The copy saved from the
  last good answer is kept, not overwritten, so a screen can still be drawn from it. The queue of taps
  keeps trying, a linked desk phone keeps being watched, and the sign-in pad takes the next PIN. Before,
  each of those three stopped until the app was restarted.

## A screen the hub could not fill

The list of checks, the floor map, the menu of a check and a dish's sheet say in their middle that they
could not be read, with **Try again** under the words, and fill by themselves when the hub is back
(`one-look.md`, "A place the hub could not fill"). None of them shows an empty list or a mark that turns for
the length of an outage.

## A saved file is damaged

One damaged file among what the app saved from the hub is forgotten and read again from the hub. It does
not stop a check from opening, and a damaged list of the saved files does not stop the app from starting.

## A device whose clock is a few minutes off

A tablet or a phone five minutes ahead or behind is common, and nobody notices it. The hub keeps the
moments that count (a dish sent, a dish made, an order's promised time, the end of tonight's rush, a bag
handed to a driver, a party put on the waitlist), so a screen that worked out "how long ago" or "is it
time yet" with its own clock was wrong by as much as that device was off, and two screens side by side
disagreed.

**The rule: whatever is counted from, compared with, or stamped for a moment the hub keeps goes by the
hub's clock, `PosTransport.nowMs()`.** The app learns how far its own clock is from the hub's from every
answer (to the second) and keeps it. Until the first answer the difference is taken to be nothing, so a
screen that has not heard from the hub behaves as it always did. A device within two seconds of the hub is
taken to be right.

What goes by the hub's clock (audit of 2026-12-24; the list of every read of the clock is in that audit's
round 7, fourth part):

- the kitchen screen's minutes and the pickup board (`kitchen-screens.md`, `pickup-board.md`);
- the floor map's rings, the waitlist and the reservations (they always did);
- on a check: "sent 18:42, 23 min ago", and whether food made still waits at the pass (a quarter of an
  hour from the moment the kitchen marked it);
- on the list of checks and on Deliveries: whether an order sent ahead is with the kitchen yet (the hub
  prints its ticket by its own clock), the marks of an order for later, whether tonight's rush still runs
  and the moment it leaves the To go button by itself;
- a new to-go order's promised time (the quote counted from the hub's "now") and whether it takes the
  rush; whether an older order's time was named by the customer;
- on a to-go order's details (third batch of that audit): the time a time button names ("30 min" is 30
  minutes from the hub's minute), the words beside the buttons ("Ready in about 35 min (busy kitchen:
  +20)", "sooner than the 20 min quote", a catering order's lead with the rush), whether a time moved on
  an order for later has passed, and, when an order becomes a delivery or stops being one, whether the
  kitchen has the ticket of an order sent ahead yet (the quote moves only until it has);
- when a bag left with a driver (`out_at`): the screen stamps it, by the hub's clock, and every screen
  reads it;
- on Today: whether the rush is on; on Screens: "heard 4 minutes ago".

What stays the device's own: a time of day as it is read (18:42 is the device's local time of that
moment), which day a calendar opens on, a time somebody types (it is read as the device's time of day; on
a to-go order's details, whether it has passed is then asked of the hub's clock), and everything the
device stamps and compares only with itself (how long a message shows, when a file was saved here, how
long the hub has not answered).

For a new screen: take the time from `api.nowMs()`; where a test hands a clock in, make it nullable and
fall back to the hub's (`now?.call() ?? DateTime.fromMillisecondsSinceEpoch(api.nowMs())`), as
`KitchenScreen` does. Never start a timer that redraws every second for it: arm one timer for the next
moment the clock alone changes what is shown (`taps-do-not-wait.md`).

Two reads that answer each other go by the same clock. A time button names its time by the hub's clock, so
"has that time passed?" is asked of the hub's clock too: asked of the device's, a short button ("5 min")
on a tablet that is five minutes ahead would name a time that tablet takes for gone, and write nothing.

Held by `test/by_the_hubs_clock_test.dart`, `test/by_the_hubs_clock_everywhere_test.dart` and
`test/by_the_hubs_clock_details_test.dart`: each case runs on a device that is right, one five minutes
behind and one five minutes ahead, and expects the same.

## The tests

`apps/pos_app/test/start_test.dart`, `test/broken_part_test.dart` and `test/dead_screen_test.dart`. The
first also holds `main` to waiting for nothing before the first screen but a named step.
`test/reading_nothing_failed_test.dart` holds the screens the hub could not fill.
