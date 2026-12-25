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
keeps nothing until it is put right. The words are few on purpose: they take the one line the box's hint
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

## The tests

`apps/pos_app/test/start_test.dart`, `test/broken_part_test.dart` and `test/dead_screen_test.dart`. The
first also holds `main` to waiting for nothing before the first screen but a named step.
`test/reading_nothing_failed_test.dart` holds the screens the hub could not fill.
