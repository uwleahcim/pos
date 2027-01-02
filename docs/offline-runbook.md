# Offline runbook

One card per failure, for every station. The app shows the card for the state it is in when you tap the
status icon (the cloud at the top right); this page is the same text, to print before go-live and keep by
each screen. The architecture page (section 4, "Staying up") lists every failure; these are the ones staff
see.

The status icon tells you which card applies:

| Icon | Meaning | Card |
|------|---------|------|
| Green cloud | Connected to the usual hub | Everything works |
| Cloud with an arrow, and a number that stays or a red mark | The hub answers and has not taken something rung in here | Something rung in here is not on the hub yet |
| Green cloud with a red mark ("!") | The hub answers and does not give this screen its list of checks | This screen may be behind |
| Green cloud with a red dot, for a manager alone | The hub answers, and its machine wants something done: an old backup, a full disk | The screens work, and the hub wants a look |
| Amber cloud with arrows | Working through a backup (the standby hub or the cloud) | Both hubs are down |
| Red cloud, and the top bar itself is red | Nothing answers; the screen is taking orders only | Hubs and internet down |
| Red cloud, the top bar its usual colour | Nothing answers and this screen has no saved menu | Not connected |

A number on the icon is how many taps are still waiting to be sent. They go as soon as the hub answers;
do not retype them.

## Everything works

- This screen is on its usual hub.
- If the icon turns amber or red, tap it: the card then says what still works.

## The screens work, and the hub wants a look

A manager or an owner is signed in here, and the rows above the card say what it is (`hub-operations.md`, "What a
manager sees of it in the app").

- Orders, the kitchen and the papers go on as usual.
- See to what is marked above on the hub, in a quiet moment. The red dot then goes by itself.
- If the icon turns amber or red, tap it: the card then says what still works.

## Something rung in here is not on the hub yet

The hub is there and the other screens work, and it does not take a step of this screen: it fails on one
check ("Not sent yet: Table A1"), or it cannot write anything down just now, or this device's clock is ahead.
The rows above the card say which.

- It is kept on this screen and sent again by itself. Do not ring it in twice.
- The kitchen has not got it: tell the kitchen by hand, and that its ticket may still come.
- Checks and the menu open as usual, and other tables can be rung in.
- If it stays for more than ten minutes, call the manager on duty.

## This screen may be behind

The hub is there, and the list of checks this screen asks it for does not come. The row above the card says since
when ("As read at 7:42 PM") and why. The other cards do not fit: nothing is down, and every table on the
map looks as it did then.

- What is rung in here goes to the hub and the kitchen as usual.
- A table that looks free may have a check. Tap it all the same: the check that is there opens.
- A new check from another screen may not show here yet. The mark goes by itself once the list comes again.
- If it stays for more than ten minutes, call the manager on duty.

## Both hubs are down: working through a backup

- Orders, checks and the menu work as usual through the backup.
- Kitchen tickets print through a screen set as print relay (Settings); printing may lag a little.
- Tell the manager so the hubs get looked at.

## Hubs and internet down: taking orders only (ADR 6)

- Take the order as usual: it is kept on this screen and sent the moment the hub answers.
- Prices and tax are estimates from the saved menu; the real check comes when the hub is back.
- Nothing prints: tell the kitchen by hand. Their tickets print, headed LATE, when the hub is back.
- Cash only: write the amount on the check. No cards, no receipts.
- Nothing is shared between screens: keep each table on the screen that took it. The floor map and the
  list show the checks this screen opened, marked "waiting to send".
- If it stays red for more than ten minutes, call the manager on duty.

What the guest hears: "Our system is down for a moment; I will take your order and we can settle in cash
or when it is back up."

## Not connected, and no menu saved on this screen

- This screen has never read the menu, so it cannot take orders until the hub answers.
- Use another screen, or check the addresses in Settings.

## This device's date or time looks wrong

The card of a screen whose own clock keeps it from the hub (a tablet whose battery ran flat comes up in
another year, and the hub's certificate is not good at that date: `tls.md`). The cloud is red as in the two
cards above, and the card says this in their place:

- Set the date and time in this device's own settings: it reaches the hub again by itself. The hub and the
  other screens are working.
- With a saved menu the screen takes orders meanwhile, as under "Hubs and internet down": nothing prints,
  cash only, each table stays on the screen that took it. With none, use another screen.
- If you cannot set the date and time, call the manager on duty. Waiting cures nothing here.

## When it comes back

- The queue drains by itself; the hub prices every line and prints every ticket that was due, each
  headed LATE with the time the order was taken. Check with the kitchen before firing anything again.
- When it comes back only the next day, checks that were closed the evening before print no tickets: that food
  was eaten (`voids.md`, "A check of an earlier day stays closed").
- Checks taken offline show their real totals once the hub has priced them; the "estimated" mark goes.
- Everything taken offline is flagged in the order log, so it can be listed afterwards.
- If the status card (the cloud icon) says "the hub did not take, kept here", nothing is lost: the hub is
  older than the app. Update the hub, then tap **Try again** on that row (`outbox.md`).
- If it says "Not sent yet: Table A1", the hub is there and fails on that one check. Everything else is
  sent. The screen asks again every half minute by itself; **Try again** asks now. If it stays, the hub's
  log says why (`outbox.md`, "A check the hub fails on").
- If it says "could not be read back, kept here", the screen's disk damaged something it had written down
  and that was not sent. The row names what it can. Look at that check, ring in what is missing, then tap
  **Dismiss** (`outbox.md`, "What could not be read back").
- A screen that worked through a backup goes back to its usual hub by itself, some half a minute after the
  hub answers again. Nobody taps anything (`which-backend.md`).

## "The hub took too long to answer"

The hub had it, and its answer did not come back: slow Wi-Fi, mostly. It may be done all the same, and the
screen says what to do:

- **"Try again to be sure"**: press the button again. Whatever you save is saved once, however often you press.
- **"Look before printing again"** (a bill, a ticket, a text): look at the printer, or at the conversation,
  first. Pressed again, it may go out twice.

## Who to call

The manager on duty first; the manager calls support for the hubs or the internet line.
