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
- `apps/pos_app/lib/live.dart`: `LiveFeed._lost` is the wait, `steadyAfter` the ten seconds.
- Tests: `test/failback_test.dart`, `test/live_test.dart`, and one test per screen named "a hub that has
  the ... and never answers".
