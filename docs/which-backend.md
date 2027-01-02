# Which backend a screen talks to

A screen has a list of addresses (Settings): the usual hub first, then the backups (the standby hub, the
cloud). The status icon says where it is: green on the usual one, amber on a backup, red on none
(`offline-runbook.md`). This page is how it decides, since the audit of 2026-11-29 (3.3).

## Every call

A call goes to the backend the screen is on. If that one does not answer (no connection, no answer in two
seconds, or an error of its own, 500 and up), the call goes to the others in the order of the list, and the
first answer is the answer. A refusal (4xx) is an answer: another backend would say the same.

## When the screen moves

| What happens | What the screen does |
| --- | --- |
| A call to the backend it is on fails, and that backend has answered nothing since the call was sent | Moves to the backend that did answer, at once |
| The backend it is on says of a step that it only reads now (503 `read_only`: the hub was made the standby) | Moves to the backend that took the step, at once, whatever else the first one still answers |
| One call is slow while the same backend answers the others (a heavy report) | Stays. That call is answered by a backup, or fails by itself; with one hub it is not shown as an outage |
| An answer comes late from a backend the screen already left | Stays where it went |
| The address it is on is taken off the list in Settings | Counts as being on none: the next answer, or the next call nothing answers, decides |
| Nothing answers a call, and nothing answered the call before it either | Red: orders are kept on the screen (ADR 6) |
| One call gets no answer at all (it ran out of time, the connection was cut), after one that was answered | Stays, and says nothing yet: the next call decides (`outbox.md`, "A lost call, a slow road") |
| The backend it is on says that it writes nothing down just now (503 `not_written`) and no other takes the call | Stays: it is there and answers what is read. What waits says why (`outbox.md`) |
| The backend it is on says it is not there (the connection is refused, a page or a door's 502 answers) and no other answers | Red at once |

Before, any answer from any backend moved the screen to it: one slow read threw every screen to the cloud,
a late answer threw it back, and each move started the change feed and every screen's reads over.

A hub that was made the standby goes on answering everything the screens read. Counted as "it answers the
others", a screen would stay on it for good, with every step sent there first, refused, and sent on. So its
own word, `read_only`, moves the screen without that count. Any other failure of one call (a 500, a busy
503) still moves nothing while the hub answers the rest.

## Finding a hub again

While no hub answers, the screen looks for one by itself, whatever stands on it and with nobody touching it:

- **Every 2 seconds at first, then every tenth of the time the outage has taken so far, at most every 15
  seconds.** A hub that restarts is found within seconds. One that is off all night does not keep the radio of
  every tablet awake.
- **At once when the device comes back in front**, from another app or from a pocket.
- The home screen, a check and the kitchen's screens ask every 2 seconds by themselves and find it first. Until
  2026-12-27 they were the only ones that did: with a report or a page of the settings on it, a screen went on
  saying that no hub answers for as long as nobody touched it.

Every place that could not be read then asks again by itself (`one-look.md`, "A place the hub could not fill").

## A report and an outage

A report is waited for up to a minute and a half, because a hub adds up a year for some seconds. A hub that is
switched off says nothing at all. So such a read goes only where a hub is:

- **In an outage that is known** the hubs are asked for their health first. A report opened then says after 2
  seconds that it could not be read. Before, its mark turned for all of the minute and a half, under a bar that
  had said all along that no hub answers.
- **A report that is out when the hub goes** is given up on 10 seconds into the outage. Not from its first moment:
  a hub that is busy with that very report may miss a call or two, and is there again before that.

## Going back to the usual hub

On a backup, the screen asks the backends ahead of it in the list for their health, aside from its calls
(no call waits for it), at most every 10 seconds, and not in the first 10 seconds after it moved. It goes
back to one that answered **twice in a row** and takes orders. So a hub that is back has its screens back
some 20 to 30 seconds later, by itself: nobody taps anything.

- A hub that answers once and is gone again starts from nothing: it has to answer twice anew.
- A hub that came back as the standby (its health says `replica`: it reads only) is not gone back to. Every
  step would be refused there and the screen thrown out again.
- Before, a screen stayed on the backup until the backup failed.

## What is sent once

Some calls cannot be taken back or told apart from a second time: a bill, a pack sheet, bag labels, the prep
list, the day's report, a list of the prices that changed, a test ticket, a reprint, a bill sample, a text
to a customer, a try of the texts, and a delivery made in Shipday.

When a backend **has** such a call and does not answer (no answer in time, the connection cut after the
call left, or the door in front of the hub answering 502 or 504 for a hub that said nothing back), nobody at
the screen can tell whether it was done. No other backend is asked, since that would print or send it a
second time, and the screen says so:

> The hub took too long to answer. The bill may still have printed: look before printing again.

When a backend could not be reached at all, nothing can have happened there, and the next backend is asked
as for any call: nothing listens at the address (refused), the hub is switched off ("Host is down", which
is what a Mac or an iPad says of a hub on its own network), or there is no way to it. The app tells by the
words of the error and by the system's number for it, which Apple's systems and Android count differently.
A hub that answers with a failure of its own (500, or 503) did not do it either. The steps of a check (`outbox.md`) and the audit
photos carry an id of their own, which a hub takes once however often it is sent: those still go to every
backend in turn.

## What is saved, and its answer is lost

Everything else that changes something may be sent twice: a setting is what it was the first time, and a new
party, a reservation or a note goes under an id the screen made (`hub-reliability.md`). So the next backend is
asked. Where none answered, the screen said "The hub is not answering: nothing was saved", and on slow Wi-Fi that
was wrong as often as right: the hub had it, and its answer alone was lost. Since 2026-12-27 the two are told apart:

- **It never reached a hub** (refused, no way to it), or no hub was there when it was pressed: nothing was saved,
  and the screen says so.
- **It left for a hub that was there** and no answer came (none in two seconds, a connection that was cut, a door
  that answered 502 or 504 for the hub):

> The hub took too long to answer. It may be done all the same: try again to be sure.

Pressed again it does no harm, so nobody has to look first. A save of the menu says which menu it was made from, and
sent twice it is refused the second time: the first one made the menu another. The menu editor, and the boxes of
a dish's price and cost in Dishes sold, then read the menu and look whether it has what they sent
(`MenuCatalog.has`). It has: "Saved". It has not: somebody else saved, and that is said as before.

## What is pressed while no hub answers

Most calls are given two seconds. A PIN gets six, a save of the menu fifteen, Shipday a minute, a video in a text two:
a hub that is busy with them needs that. Where the bar already says that no hub answers, such a call is not sent
before a hub has said that it is there: the backends are asked for their health first, which takes two seconds each at
the most. With none there the screen says at once that the hub is not answering, and that nothing was done.

Before 2026-12-29 each of them was waited for in full. With the hub's machine switched off, which says nothing at all,
a PIN turned for six seconds at every try and a save for fifteen, and a bill ended with "It may still have printed:
look before printing again", though there was no hub that could have printed it. (The reports had this since
2026-12-27.) The steps of a check are sent as before: nobody waits for them.

## The change feed

The feed (ADR 7) follows the screen to the backend it is on. When it ends it is opened again after 1, 2, 4,
then 8 seconds, each wait a time of the screen's own between half of that and all of it, so that the twenty
screens of a location do not all come back in the instant the hub restarts. The waits start over once a
feed has held for ten seconds, not when the hub says hello: a hub that greets and ends the stream at once
used to be asked again every second.

## For whoever changes this

- `apps/pos_app/lib/api/transport.dart`: `PosTransport._send` is every call; `_answeredBy` and
  `_aliveSince` decide a move, `awayAfter` says how many calls in a row may be lost before the screen is
  on none, and `_wordOf` reads the word of a hub's own 503 (`read_only` of the standby, `not_written`);
  `_askAhead` and `_goBack` are the way back (`probeEvery`, `failbackAfter`); `once:` on `_post` marks a
  call sent once, `neverReached` says whether a failed call can have reached a hub at all, and
  `ApiException.unsure` with `tookTooLong` are what a screen says of it.
- A new call that prints, texts or reaches an outside service passes `once: true`, and its screen words
  the failure with `tookTooLong`.
- Any other call that is no read is `changes:` to `_send` (`_post`, `_put`, `_delete` and `_withFailover` see to
  it). Lost on its way to a hub that was there it is `unsure` as well, with `ApiException.again`: it may be sent
  again. `notDone` (`lib/why_not.dart`) words both. A call that makes something new therefore carries an id of the
  screen's (`MadeOnce`), or is refused the second time with words that say why.
- What is given longer than the usual wait (`timeout:`) goes only where a hub is, whatever it does: `_there` is the
  health `_send` asks first in an outage that is known. A read among them says `reading: true` (`_get` and
  `_getText` do): it is also given up on ten seconds into an outage that begins while it is out (`_whileThere`,
  `givenUpAfter`).
- `apps/pos_app/lib/live.dart`: `LiveFeed._lost` is the wait, `steadyAfter` the ten seconds; `_look` with
  `lookFirst` and `lookMost` is how a hub is looked for while none answers.
- `apps/pos_app/lib/screens/not_read.dart`: `AsksAgain` asks again by itself, by the `HubLink` that stands over
  every screen (`lib/main.dart`). Its `onAgain` is called with nobody at the screen, so it reads and never opens
  a box. It stands in `NotRead` and in the bar of a page that stays up while it cannot be read again (`readBar`),
  so a new page that is drawn with those two has all of this for nothing. What was lost on its way with the hub
  there is asked for again after two seconds. **Whether it was lost is said by whoever knows why it is missing**, and
  nothing else tells it: `NotRead`, `BoxNotRead` and `readBar` are handed an `Unread` (`unread` in `lib/why_not.dart`
  makes it of the `ApiException`, whose `away` says it), and an `AsksAgain` by itself has to be told `lost:`. How the
  terminal's other calls ended says nothing of the one that is missing: of five answers a page asks for at once, that
  one is as missing when the other four are there. It used to be told by that (`callLost`, gone since 29 December 2026),
  and 23 of the 184 ways to lose one answer on a screen ended at a **Try again** that nobody had to press for the
  others. `test/one_answer_lost_test.dart` goes over every screen, with another call answered in the very moment the
  one is lost.
- **What a page asks for only once, and would do without in silence** (which printer serves a station, the food cost
  aimed for, what the hub makes of a dish's price), goes through `PosTransport.orOnceMore`: asked for once more at once
  where its answer was lost with the hub there. So does **the page of a dish that was tapped**, on the menu or on the
  check, on a device that has no copy of it yet: nobody has to tap it twice. What says itself that it could not be
  read needs no such thing.
- A screen that asks at a pace (`SafetyPoll`) says that it missed one (`missed`), and its next read then comes in
  two seconds, not in thirty: what it reads beside its main read too (Shipday's picture on Deliveries, the book beside
  the waitlist), and what the home screen keeps for its buttons (`StaleRead(lost:)`, `_lost` in
  `lib/screens/orders/reads.dart`). What hangs on a check goes with it (`_readLines` in
  `lib/screens/order/reading.dart`): the customer's note and tags, their calls and texts, the party the host seated.
  Each read says whether it was given. Lost once, a note that says "peanut allergy" used to stay away for as long as the check was up, and
  nothing on the screen said that it was missing. The same goes for what a check asks of the location
  (`_readTerms`): the allergens, without which there is no Allergy button, and for a to-go order the quote times,
  without which it cannot be made a delivery there and nobody hears what a big order adds, and what a delivery
  costs, without which it could go out with no fee. The form of a call asks again the same way for who is calling
  and for the tables booked at that number (`_lookAgain` in `lib/screens/order_details.dart`).
- Tests: `test/failback_test.dart`, `test/live_test.dart`, `test/lost_call_test.dart`, one test per screen named
  "a hub that has the ... and never answers", and `test/back_by_itself_test.dart`: every screen of the list in
  `test/every_look.dart` is opened with no hub answering, and must be there once one does.
