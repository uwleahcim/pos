# Taps do not wait

The owner, 2026-12-24: "making everything work seamlessly with out hiccups, pauses, and breaks."

What a tap does shows in the next frame. Nothing stands between a tap and the screen that the screen does
not need: not this device's disk, not a question to the hub whose answer the screen already holds, not a
redraw of what nobody sees. This page lists what was in the way until 2026-12-24 and the rule that keeps
each out. What a screen does while no hub answers is in `outbox.md`; the cards under Settings, Performance
(`apps/pos_app/README.md`) measure what is left.

## A tap shows before the disk has it

A dish rung in, a count changed, a void, a send: each goes into the queue of what waits to be sent
(`lib/outbox.dart`), and the check draws from that queue. The screens are told as soon as the tap is in the
queue. The tap is then written to this device's disk, and only after that sent to the hub, in that order,
as before.

Before, the screens were told after the write, which itself waited for the write that took the tap before
it off the file: a dish showed one or two flushed disk writes after its tap.

Rules: `Outbox.addAll` tells its listeners in a microtask, never inside the call (a check that is closing
queues what was said of it while its widgets are being taken down). It tells them again after the write
only when what the disk said changed (`diskTrouble`, which the status icon shows).

## A hub's answer shows before it is saved

A read whose answer is kept for when no hub answers (the floor, the wait list, the menu, a dish's choices,
the quote times) hands the answer to the screen first and saves it after (`ReadCache.keepText`). Before, two
flushed files, the answer and the index of what is saved, stood between the hub's answer and the screen: the
first tap on a dish with choices opened its tray only after both.

An answer on its way to the disk counts as saved: `has`, `readAt` and `names` say so, and `get` reads it
back from memory, so a hub that goes away the moment after it answered still finds the copy. Two saves of
one answer are written in the order they came. An answer the disk refuses is let go of, the copy saved
before it stands, and the status details say what the disk said, as before. A save that fails in a way
nobody wrote for is kept under Settings, Performance, **What went wrong** (`when-something-breaks.md`), and
is not in the way of the save behind it.

Rules: a new kept read goes through `_repeated(..., remember:)` and gets this for nothing. A test that looks
at the **files** awaits `cache.settled()` first. The tax rates and the rounding rule (`fresh:`) are still
waited for: a check is estimated from them the moment it is drawn.

## What the screen holds opens the dialog

- **To go** opens with the quote times the home screen read last (it reads them for the rush on its button
  and is told when a setting changes). The order asks the hub itself as it opens, once, and takes what it
  answers.
- **Pay & send** opens its dialog with the quote times this device read last (a to-go check reads them as it
  opens): they say whether the channel may pay at pickup. The hub is asked meanwhile, for the next one.
- **Discount** asks for its rules and the guest's points together, not one after the other, and the rules a
  hub says are unchanged are not read through again. It opens after 0.15 seconds at the latest (below).

Before, each asked the hub first, every time. With no hub answering that was two seconds for each address
before a to-go order opened or anybody could take cash.

What this costs: a change a manager made to pay-at-pickup in the last moments can miss the one Pay & send
dialog opened as the change is saved; the next one has it. A to-go order opened in those moments shows the
old quote time until the hub answers the order's own question.

Rule: where the screen, or `PosApi`'s `...Held` getter, has an answer, a tap is answered from it, and the
hub is asked without being waited for (`_coursingNow`, `_seatsNow` in `lib/screens/orders/checks.dart` are
the pattern; `_quotesNow` beside them asks nothing, because the order asks as it opens). Only with nothing
held is the hub asked first. A hub too old to name its answers leaves the `...Held` getter empty: what the
screen read itself is the second place to look (`quotesHeld ?? _quotes`).

## No tap waits out a hub that is known to be away

While the bar already says that no hub answers, a read this device has a saved copy of (the menu, a dish,
the floor, the staff) is answered from the copy at once, and the hub is asked behind it, one call per read
at a time. A check read before the outage stands from the first frame the same way. Before, each such read
waited two seconds at every address of the hub first, at every tap, for as long as the outage lasted. What
the screen of a check shows meanwhile, and what happens when the hub is back, is in `through-an-outage.md`.

## A box on bad Wi-Fi comes from this device

A tap on a dish with choices asks the hub for them, unless they were read since the menu last changed. Where the
hub is there and its answer takes its time, or is lost on its way, the tap waited up to two seconds, and a second
tap in the meantime added the dish twice. After 0.15 seconds (`PosTransport.tapPatience`) the copy on this device is
handed over (`PosApi.item` in `lib/api.dart`), where it is of the very menu that is on the screen; the hub's own
answer, when it comes, is what the next tap gets.

The other boxes that ask the hub before they come up do the same: **Discount**, a comp, a void, **Reopen**, a
gratuity taken off, the bill's printer, the table of a reservation, a shift written in, a reservation for whoever is
calling. What they ask for (the rules, the staff, the floor, the day's reservations, what the guest's points are
worth) was read before by any device that is not new.

What this costs: an option that ran out a moment ago can be offered once more, and so can a rule that a manager
changed in that very moment. The hub refuses it then, and says why.

Rule: a read that stands between a tap and its box is asked with `soon`. A page that keeps what it shows, or writes it
back (Location, Settings), never asks so: it would keep an old answer.

## A dish's total follows the tap

What is picked in a dish's sheet changes its total in the next frame: the screen works the price out from the menu
(`localPrice`), and the hub says its own a moment after the last tap. Before, Add stood there at the price of what
was picked before until the hub had answered, 0.2 seconds on a good day and two on a bad one. An answer to what is no
longer picked is dropped: Quart, then Pint, could end at the quart's price. The two sums are held to each other by
`backend/tests/contract/golden.json`.

A dish of the check opens once however often it is tapped, and is read once; so does every other box that asks
something first ([a-second-tap.md](a-second-tap.md)).

## The home screen is there when somebody signs in

The app builds the home screen anew for whoever signs in. The list of checks and the floor map start from
what this terminal read last (`ordersHeld`, `floorHeld`), in the first frame, and the hub is asked as it
always was. Before, the list stood empty, saying that nothing was open, and a mark turned where the map
would be, until the hub answered: every sign-in, on every screen.

What this costs: a check another terminal closed in the last moments can show for as long as the hub takes
to answer, and then goes. A hub too old to name its answers leaves nothing held: the home screen shows the
reading mark then, as a terminal does that was just started.

## Signing in does not redraw the whole app

The app is built again whenever somebody signs in, signs out, locks the screen or switches **Mine**. A look
(`PosTheme.light`, `PosTheme.dark`) was built anew each time, and a look built anew never equals the one
before, so every widget spent 200 ms animating from the look it had to the same look. Each look is now built
once and kept (`lib/screens/theme.dart`), for its brightness, contrast, palette and system.

Rule: nothing reads the time, a setting or the session inside `PosTheme._build`: what a look depends on is
in its key. A developer's hot reload lets go of the looks kept (`PosTheme.forget`).

## What is under an open check is left alone

The home screen and the floor map listen to the queue for the marks they show. Under an open check nobody
sees them, and every dish rung in built both again. They are now built for the queue only while in front,
and once when they come back to the front.

## A big answer is read by a worker

The guest list of a year is some 19,000 guests and a couple of megabytes. Decoded and made into objects on
the thread the screen is drawn on, it held the screen still for a tenth of a second on a Mac and half a
second or more on a tablet. An answer of 200,000 characters or more is now read by a worker
(`PosTransport._readBig`, as every dish's choices already were); a smaller one is read at once, because
starting a worker costs more than it does.

Rule: a new read whose answer grows with the months (a list of every guest, order or text) is read with
`_getText` and `_readBig`, by a function that stands by itself. A worker started inside a widget test never
ends (the clock there is the test's own), so the terminal of a widget test reads a big answer where it
stands (`atOnce` in `test/hub.dart`).

## A picture in a tile is decoded for the tile

A decoded picture takes four bytes a dot whatever its file weighs. A customer's photo in a text (twelve
million dots, 48 MB) was decoded whole for a tile of 132, and so was each step's photo in a check's history
for a tile of 44. Both are decoded for their tile now (`tileDecodeWidth`, `lib/screens/tile_picture.dart`);
shown large at a tap, a picture is decoded whole, as before.

## A device that runs for weeks

Nobody starts an iPad anew in a restaurant. What a screen leaves behind when it is closed is there once for
every time it was open: a listener left on the queue, the sign-in or the hub's feed holds the whole of a
screen that is gone, and is called at every tap.

- What a screen puts on something that lives longer than it, it takes away in `dispose`: its listeners, its
  subscription to `api.live.changes`, its timers.
- Words it lays out itself (`TextPainter`) it disposes as soon as they are drawn or measured. The floor
  editor draws its whole plan anew at every frame while a table is dragged, and disposed none of its words
  until 2026-12-29.
- What the app itself gathers has an end: the last 64 answers of the hub, the last 20 things that went
  wrong, the last 500 calls a desk phone was followed through.

`test/screens_closed_test.dart` opens every screen on the list of scenes (`one-look.md`) and leaves it, before
its first answers and with the next ones on their way. Nothing may be thrown, no timer and nothing undisposed
be left, and once Dart has collected its garbage nothing may hold any part of it (`test/leaks.dart`).

## Looked at and left

- **A menu change forgets what is known of every dish's choices** on every open check, so the next tap on a
  dish with choices asks the hub (and has the device's own copy after 0.15 seconds, see above). The audit
  proposed keeping them until the menu's revision moves. That would be wrong: an 86 of an **option** changes
  a dish's choices and does not move the revision. Left as it is; the question to the hub is answered
  "unchanged" in a few milliseconds.
- **Camera frames with hands-free switching on** reach the screen's thread fifteen times a second. To be
  measured on a device with the Smoothness card first.
- **The name search of the guest list** lowercases each name at every key (19,000 short strings, a few
  milliseconds). Not measured as felt; left.
- **The start reads this device one step after another** (`when-something-breaks.md`). No tap waits on it.

## Tests

`apps/pos_app/test/taps_do_not_wait_test.dart`, `item_sheet_test.dart` for a dish's sheet, and one test each in
`texts_test.dart` and `check_history_test.dart` for the tiles. `reading_nothing_failed_test.dart` holds the home
screen at a sign-in.
