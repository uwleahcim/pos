# A hub that runs for months

A hub is started once and left alone: through the nights the clocks change, a router that drops a
connection without saying so, a database that is away for a minute, a service that answers slowly or not
at all. This page lists what came out of the audit of 2026-11-29 for that (`audit-2026-11-29.md`,
workstream 4), and the rules later work on the hub keeps. Each item was reproduced with a failing test
before it was changed; where the audit's reading did not hold, that is said. A review of the work on
30 November found more of the same kind; what it found is under "The review of 30 November".

Nothing here changes what a screen shows on a good day. The app is not changed: after merging, the hub is
updated (`sudo hubctl update`) and that is all.

## The restaurant's clock, and a clock that only counts

- **Every time a person reads is the restaurant's** (`POS_TIMEZONE`, through `pos.localtime`): on a
  ticket, a bag label, a pack sheet, a bill, a prep list, a day's report, and in the "running late" text.
  They were read off the machine's own clock, which is the restaurant's on a hub set up by `bootstrap.sh`
  and UTC in the cloud or on a hub set up by hand.
- **A day is the day of service**, four in the morning to four the next, for the order numbers too
  (`counter-mode.md`): an order taken at half past midnight takes the evening's next number.
- **The day's most of a map service starts over at the restaurant's midnight** (`delivery.md`), not at
  seven or eight in the evening (midnight UTC).
- **A wait goes by a clock that only counts** (`time.monotonic`, handed in as `ticks`), and a moment that
  is written down by the clock on the wall (`now` or `clock`). A hub whose clock is set (by hand, or by
  the network after a long time without it) waited by the wall clock: set back an hour, Twilio was not
  asked for new texts for an hour, a text did not get its next try, and the tunnel's program was not
  started again. This holds for the texts (`pos.texts.Listener`, `pos.twilio.TwilioMessenger`) and the
  tunnel's keeper (`pos.online.tunnel`).
- **An early clock-in is told by the hours that really pass**, which is not what the wall clock shows on
  the two nights a year it is set (`time-clock.md`).

## The database

- **One pool of connections** (`pos.db`): every store takes its hold on the pool of its database with
  `db.pool(dsn)`. The pool opens with the first hold and closes with the last. It keeps 2 connections at
  rest and opens 16 at the most (`POS_DB_POOL` in `/opt/pos/.env` for a bigger house). There were 24
  pools, one for each store, and none was closed when the hub stopped.
- **The hub closes what it opened** as the last thing it does (`app.state.close_stores`). A store that
  was handed to `create_app` is its owner's to close.
- **A restart of PostgreSQL is not seen by a call.** PostgreSQL hangs up on every connection when it
  restarts, and the pool did not know until it handed one out: with eleven connections open, eleven of
  the next twenty calls were answered 500. A connection is now asked whether it is still there as it is
  handed out (one empty statement, about a tenth of a millisecond, three to six times in a call that
  reads the database). One that is gone takes the others at rest with it. The pool by itself takes one
  dead connection away at a time and sleeps a second, then two, before it hands the same caller the next,
  so the asking alone made the first call after a restart wait out its three seconds and fail.
- **A call waits three seconds for a connection** (`db.WAIT`), where it waited the pool's thirty; a
  store that says its own wait (`db.pool(dsn, timeout=)`) keeps it. A restart that is over within those
  seconds costs the calls that met it a wait and nothing else.
- **A database that is away is said so**: 503 `no_database` in JSON, and one line in the log for the
  call (`pos.api.database`). It was 500 in plain text after thirty seconds, with a page in the log for
  every call. The answer is given by a layer around the whole hub and not by the routes, because the
  gate every call passes and the reading of who is at the screen ask the database before a route is
  reached. It answers any `psycopg.OperationalError` so, and leaves an answer that has begun alone.
- **The hub answers again within about a second of the database being back**, however long it was
  away. The pool gives a try for a new connection up after two seconds (`db.AGAIN`): at once, a second
  later, and at two seconds, all while the call that set it off still waits. Whoever asks next starts a
  new try at once. Before, a try went on for five minutes with a wait that doubled, and nothing started
  a new one while it slept: after forty seconds away the hub answered nineteen to twenty-two seconds
  after its database did.
- **Only the start is patient**: the first hold on a database waits thirty seconds for one that is not
  there yet (`db.FIRST`), asking again every three, and says once in the log that it waits. A hub and
  its database that come up together after a power cut are the case.
- **The image starts the hub from its factory** (`uvicorn --factory pos.api.app:create_app`), with one
  worker: the printers' lines, the change feed and the PIN lockouts live in the process. (The print jobs
  themselves, the event photos and the day's order numbers did too until migration 3; they are in the
  database now, `hub-operations.md`, "What a restart keeps".) Loading `pos.api.app` builds no hub and
  opens no database.
- **A setting is read from the database once in two seconds** at the most, each by itself; a save on
  this hub is known at once. A save on the location's other hub is known here within two seconds.
- **Nothing reads the database on the server's loop.** A handler that is `async def` hands a read to a
  thread (`run_in_threadpool`), or a slow database holds up every screen's stream. The gate every call
  passes is held to it too (`pos.api.screens`): it asked the list of enrolled screens on the loop, read
  again every five seconds and written to once a minute for each screen, until the audit of 2026-12-09
  found it.
- **The menu is read as one picture** (`REPEATABLE READ`, read only), an 86 is written down before it
  goes on this hub's board, and a standby answers 503 `read_only` to an 86 and to a save. A dish sold
  down to nothing by an order is written down first too. The board itself is never changed in place: a
  change puts a new board where the old one was, so whoever reads it reads one that holds still.
- **Order numbers on a hub that was a standby**: the day's last number is a row of the database
  (`order_number`, migration 3), which a standby has as its primary wrote it, and each number is taken
  from that row in one statement, inside the transaction that stores its order. A hub that takes over
  goes on from it; no hub counts in its own memory any more. (Before, it counted the day again from the
  orders when it was in charge.)
- **An older day's orders are read by that day alone** (`index(opened_until=)`).
- **A change to a shift on the time clock is written over the shift as it was read, or not at all**
  (a row lock): a punch made over a manager's correction is made again on the shift as it is now, and a
  correction made over a punch is refused (`changed`), so neither undoes the other in silence.

## A write that is held up

The shift test of 2026-12-25 (faults, finding 1) held up one write to the order log, as a disk that stalls
or a lock that another connection holds does, and every screen froze, what it reads and `/health` with it,
until the write was let go. Every step a screen sends ends at one place, the log's table, where one write
goes at a time. The writes behind the first waited inside PostgreSQL, with no end, each on one of the
hub's 16 connections. The screens gave theirs up after their 2 seconds and sent them again, and within 5
seconds all 16 connections were waiting and nothing could be read.

- **One write at a time goes from this hub to the log, and the others wait in the hub**, holding no
  connection (`pos.sync.pgstore.Turn`). They used to line up in PostgreSQL, a connection each: 6 to 13 of
  the 16 in an ordinary service of 18 to 25 screens, and none now.
- **A write waits three seconds and no longer** (`db.WAIT`, the same number as the wait for a
  connection): for its turn in the hub, and for a lock in the database (`lock_timeout`, asked for that
  one transaction and gone with it). A write that is given up has left nothing in the log.
- **It is said in a word of its own**: 503 `not_written`, "The hub cannot write this down just now. Try
  again in a moment." The database is there and what is read goes on, so it is not `no_database`. A
  write that got no connection in time, or whose connection broke, is `no_database` as before, and says
  nothing about the log either way.
- **While the log takes nothing, one write at a time tries, and every other is told at once** (in 3 to 4
  thousandths of a second, measured), before the call holds anything for its step or takes a number of
  the day (`PgOpStore.admit`, which `POST /orders/{id}/ops` asks first). A write that has been at the log
  for three seconds without coming back counts as held up too: that is what a disk that stalls in the
  middle of a write looks like. The first write the database answers ends it: one that goes through, or
  one it refuses for a reason of its own (a standby).
- **Two lines in the log for the whole of it**, where there was a line a call: one when the first write
  is given up, one when writes go through again, with how long it was.
- **Nothing is lost on a screen.** A step that was answered 5xx stays in the outbox and is sent again
  every 3 seconds until a hub takes it (`outbox.md`), and the hub knows a step by its id, so one that is
  sent twice is there once.
- **The screens say what it is.** The hub is there and answers what is read, so the top bar stays as it is,
  nothing rung in is written down as taken offline, and the status card says beside what waits: "The hub
  cannot write anything down just now. It is asked again by itself." An app from before this one takes it
  for a hub that is away: "The hub is not answering" comes and goes with every try. With a backup hub that
  takes steps, they go there.

Measured on a practice hub with 18 screens ringing, while another session held a lock on the log's table
for 30 seconds. Each was run twice, on a machine that was busy with other work (load average 5 to 18 on 4
cores), so the thousandths are rough and the counts are not:

| | Before | Now |
| --- | --- | --- |
| `/health`, the open checks and the 86 board, each asked once a second with 2 seconds of patience | No answer from the first or the fifth second until the lock was let go (1 of 13 and 16 of 26 answered) | All answered (87 of 87, twice), the slowest in 63 ms |
| The hub's connections that waited for the lock | All 16 | 1 |
| A step sent meanwhile | No answer within 2 seconds (95 and 103 of them) | 503 `not_written` after 3 to 4 ms (154 and 145 of them); the one that tries has no answer within 2 seconds (17 and 11) |
| The hub's log | 106 and 74 lines "the database did not answer", and three of the hub's loops failed a round | 2 lines |
| The first step taken after the lock was let go | After 0.2 and 0.3 s | After 0.9 and 0.02 s (1.6 s at the worst of four runs) |
| Steps lost, or there twice | None | None |

In an ordinary service nothing was found to be slower: 25 screens for 30 seconds had 1,991 and 2,277
steps taken before and 2,242 and 2,155 now, half of them within about 0.19 s before and 0.17 s now.

What this does not cure:

- **A disk that really stalls** holds up every write of the hub that has to be put on the disk (the
  print log, when a screen was last heard), each on a connection, and not the order log
  alone. Only the lock was tried here; no disk was stalled.
- **A lock that keeps readers out as well** (`ACCESS EXCLUSIVE` on the log's table, which nothing in the
  hub takes while it serves) holds up what is read inside PostgreSQL, as before.

## An answer this app does not know

A hub is updated in a minute, and a screen is rebuilt when somebody gets to it: for an evening or a week the
two are of different versions. What a newer hub adds to an answer is passed over by an app that does not
know it, and what an older hub leaves out has a value of its own in the app
(`apps/pos_app/test/answers_test.dart` holds both). What is left is an answer the app can make nothing of:
a field that is gone, or that holds something else than it did.

- **It is a failure of the call, whichever call it was** (audit of 2026-12-24): "The menu could not be read.
  The hub and this app may be of different versions." In most of the app's 223 calls it was an error of the
  program's own, which no screen is written for: a page stood on its loading mark for good, a Save button
  never came back.
- **Of something that was done nobody says that it was not.** The hub said yes, and only its words were not
  understood: "The hub's answer could not be read. It may be done all the same: try again to be sure." For
  what is sent once (a print, a text): "The prices may still have printed: look before printing again."
- **There is one way to read an answer**: `.read(...)`, inside the call (`_Answer`,
  `apps/pos_app/lib/api/transport.dart`). A call hands a screen a thing of the app's own (`SignedIn`,
  `BackOffice`, `MenuHistory`), and never the answer: a screen that took one apart by itself met the same
  error on its own.
- **A page never says that there is nothing because its list did not come.** The list a page is about (the
  kitchen's tickets, the day's reservations, the rooms of the floor, the reasons of a setting) was read as an
  empty one where it was gone from the answer: "No reservations" where nobody knew, and a page of settings
  could send nothing back in place of what stands. Such an answer could not be read, like any other. What
  hangs on a row (tags, a picture), and what came with a later hub, is passed over as before.
- What the app tripped over is kept with the failure (`ApiException.cause`), for whoever looks into it.

`apps/pos_app/test/odd_answers_test.dart` has one call of each kind, `own` in
`apps/pos_app/test/answers_test.dart` the lists that no answer is read without, and `Hub.garbled` in the app's
stand-in hub does what it is sent and answers what no app can read.

## Memory

- **A print job that printed lets go of its bytes.** It is known by its id for six hours, so that asked
  for again it prints once; no more than 2,000 are remembered. One that has not printed is kept whole.
- **A long line on a ticket is wrapped in a loop**, so a note of a few thousand words prints.
- **No more than eight answers to "the menus open now" are kept**, where every channel and language
  anybody asked for was kept for as long as the hub ran.
- **A few threads ask the map services** (8 of each kind, `pos.maps.Asking`), where every asking
  started a thread of its own: a service that hangs holds that many and no more.
- **The day's count of what the map services were asked is kept in the database** (`map_asked`), so a hub
  that is started again goes on counting where it stopped.
- **Every open check is remembered, however many there are** (`pos.sync.views`). The hub keeps each order
  as its log replays it until the order changes, so that the list of checks, the floor and the kitchen's
  screens, which read every open check at every change, read nothing from the log while nothing changed. It
  kept 2,048 orders, open or not, and let the least recently read go. Checks that nobody closes stay open
  for good (a tab, a test, a to-go order never handed over; and nothing closes a check by card until
  payments are built), and with more of them than that every such read replayed the ones that did not fit,
  for every screen, at every change: 952 checks a read with 3,000 open and 3,952 with 6,000, which made a
  read cost the hub twice and three times what it costs without (shift test of 2026-12-25). The open
  checks are now kept apart and are not counted. What is not open is kept as before, 2,048 orders.
- **What the open checks may take has a ceiling by memory**, not by number: 512 MB as the hub reckons it
  (6 kB a check and 10 kB a dish, a little over what was measured: 46 kB for a check of five dishes, 85 kB
  for a dinner's check of eight with choices and payments), which is some 9,000 checks of five dishes and a
  quarter of what the API may take (`POS_API_MEMORY`). Past it the least recently read are let go and
  replayed when asked for, as all of them were past 2,048: slower, and no more memory. A check that is
  closed or voided leaves the open ones when it is next read, and at the latest when the open checks are
  next listed.

## The services the hub asks

- **GloriaFood** hands an order over once: each account's orders are written down before the next account
  is asked, and the hub writes down that it is asking before it asks, so that a hub cut off before it wrote
  the answer down is found out by the one that starts next, which tells a person (`online-orders.md`, "A
  hub that is cut off while it asks").
- **The PBX** is asked whether it is still there after 30 seconds without a word, and taken for gone when
  it does not answer within 5; the hub then connects again (`desk-phones.md`).
- **Apple** (`push-relay.md`): a push refused for the hub's own expired token goes once more with a fresh
  one; a phone Apple says is gone (410) is forgotten; every phone of a push is asked for at once. A phone
  refused as `BadDeviceToken` on both of Apple's environments is **kept**: that is also what a hub
  holding another team's key is told for every phone, and forgetting them all would be worse than asking
  again.
- **Shipday** (`shipday.md`): told that it is asked too often about an order that left its list, the hub
  rests that question for a minute, goes on reading the list, and counts no try. A round a person asked
  for reads the list and what became of the one delivery the tap is about, nothing else.
- **The call recordings**: one recording at a time for each call, not one for the whole hub; a recording
  is moved onto the shelf whole or not at all.
- **Texts** (`text-inbox.md`): a conversation read a page at a time never ends a page in the middle of the
  texts of one second, so none falls between two pages.
- **Each service's connection is closed** when its key is replaced and when the hub stops: Geocodio,
  Google, Mapbox and Azure Maps (roads and lists), GloriaFood, Shipday. One that was handed in is its
  owner's to close.

## Stopping

Five loops run beside the API: the asking of Twilio for the texts that came, GloriaFood's minute, Shipday's
round, the look at the PBX's recordings, and the printers' second chance. Each has `stop()`: it ends in the
middle of its wait, waits two seconds at the most for the round it is in, and can be started again.
GloriaFood's minute alone waits longer, eight seconds (`pos.online.service.STOP_SECONDS`): what GloriaFood
is answering in that moment it will not give again, so the answer is waited for, written down and put on the
POS, also when it was a person who asked (Ask now), in the same eight seconds. As the hub stops (`lifespan`
in `pos.api.app`):

1. the screens' streams end; the watchers of keys and staff, and the look for what is still owed for a
   stored step (`after-a-step.md`), are cancelled and waited for, so none is still on its way to the PBX
   watcher; then the PBX watcher stops;
2. the five loops and the screens' change feed are told together, and each is waited for (the feed's
   look at the database is on a thread, and is over before the database is given up). With the printers'
   second chance the printers' lines are told too (`Lines.stop`): none is started any more, each ends after
   the paper its printer is taking, and that paper is waited for, four seconds at the most, so that it is
   written down as printed before the database is given up (it would come out again after the start).
   The lines are waited for once more when GloriaFood's minute is over: an order it put on the POS in its
   last moment was sent to the kitchen after the lines were told;
3. the push relay, the way in and the texts' line are closed; the texts' line waits two seconds at the
   most for a text that is on its way to Twilio;
4. the connections the hub opened to GloriaFood, Shipday and the map services are closed;
5. the hub's hold on the database is given up, whatever went wrong before. The photos' store first lets
   a look for what is too old end, if one is under way (`PgPhotoStore.close`, three seconds at the most).

All of it together can take longer than the ten seconds Docker gives a container to stop, so the API's
service has `stop_grace_period: 25s` in `infra/hub/docker-compose.yml`. The eight seconds for GloriaFood
are what those 25 leave: three are the server's own before step 1; four are the papers of the orders that
round put on the POS, two the text and three the photos' look after it (steps 2, 3 and 5); and five are
kept to spare. `tests/test_hub_stops.py` holds that sum, so whoever changes one of the figures is shown
the others.

Every part is stopped by itself (`_end`, `_ended` in `pos.api.app`): one that raises is written to the
log and keeps none of the others from being stopped. A loop that will not stop keeps none of the others
running. A key typed after the hub stopped starts nothing. A paper that is being handed to a printer
still is; one that waits prints after the next start if its order asks for it again. As a rule the hub
is gone a second or two after it was told. At the worst (GloriaFood slow to answer in that very moment, a
slow printer taking that order's ticket, a text on its way and the photos' look under way) it needs
about twenty seconds, the server's own three among them, inside the 25 its container is given. A round of
GloriaFood's that is still not over after its eight seconds is cut off, and the hub that starts next says
so.

## Small files

`pos.files.write_whole` writes a small file (the tunnel's token, the door's secrets, the status, a photo)
beside its place under a name of its own, puts it on the disk and then moves it into place: a hub that
loses power in the middle has the old file or the new one, never half of one.

## Rules for later work

- A new store takes `db.pool(dsn)`; it opens no pool of its own. It makes no table of its own either: its
  table is a new migration (`migrations.md`), and the hold it takes has brought it.
- A new loop gets `stop()` with an event of its own for every start, and a line in `lifespan`.
- A new connection to a service gets `close()`, and closes only a client it opened itself.
- A wait goes by `ticks`; a moment that is written down, by the wall clock. A test hands in both.
- A time a person reads comes from `pos.localtime`, never from `datetime.now()` or
  `datetime.fromtimestamp()` without a zone.
- Nothing reads the database on the server's loop.
- A change to something two people can change at once is written over what was read (`was=`), or refused.
- A part that `lifespan` stops goes through `_end` (a plain call) or `_ended` (one that is awaited), so
  that it cannot keep the parts after it from being stopped.
- What several threads read without a lock is exchanged whole and never changed in place (the menu's
  board, the map services' lists): build the new one aside, then put it in place in one step.
- What a relay is handed is a copy (`JobStore.claim`), and only the one that holds a job can say it
  failed (`by`). A word that comes late about a job that printed changes nothing.
- The difference of two wall-clock times is checked from both sides (`0 <= now - then < ...`): a clock
  that was set back makes it less than nothing, which is not "a moment ago".
- A call to a service catches `(httpx.HTTPError, RuntimeError)`: a closed connection raises the second.
- A lock that a call from a screen takes is never held while the database or a printer is asked anything
  (`Lines._lock`, `PgPhotoStore._tidying`): ask with nothing held, and let whoever comes meanwhile leave word
  (`Lines._woken`) that is looked at under the lock afterwards.
- Work that a call sets off and that can take long (taking away the photos that are too old, going through
  their folder) runs on a thread of its own, one at a time, never before the call is answered; `close()`
  tells it to end and waits for it a moment.
- What the hub cannot do as it stands, while the hub itself is fine (a photos folder it cannot write), is
  answered with 409 and never with a 5xx. To the app a 5xx is a hub that failed: the screen leaves for the
  next address, or says that nothing answers. Only three words are meant to send it on, all 503:
  `read_only` (this hub is the standby), `no_database` (this hub's database does not answer) and
  `not_written` (this hub's order log takes no write just now: with no other address the app stays, and
  does not say that the hub is away).
- A write to the order log waits `db.WAIT` and no longer, for its turn in the hub and for a lock in the
  database, and what waits for its turn holds no connection ("A write that is held up"). A call that
  holds something for its step (a lock of the hub's own, a number of the day) before it writes to the log
  asks `store.admit()` first, with `getattr`: the log in memory has none. A new way into the log that
  holds nothing needs no asking: `append` refuses by itself.
- Whatever asks the database for every call before a route is reached (a gate, the reading of who is at
  the screen) is added to the hub before `NoDatabase` in `create_app`, so that it sits inside it. A
  failure of the database that comes up outside it is a 500 in plain text again.
- Nothing waits longer than `db.WAIT` for a connection without saying why (`db.pool(dsn, timeout=)`), and
  a loop that asks the database catches what it raises and comes round again: no part of the hub keeps a
  connection of its own that would have to be opened again by hand.
- A hub that stops waits a moment for what would otherwise be done twice after the start (a paper a
  printer is taking: `Lines.stop`) or be lost (an answer GloriaFood is giving: `OnlineOrders.stop`), and
  the container is given the time for it (`stop_grace_period`).
- An `INSERT ... ON CONFLICT (one column) DO NOTHING` is safe against the same row arriving twice in one
  instant only where that column's index is the table's one unique index. PostgreSQL waits out a row
  that is arriving on the index the statement names, and raises `UniqueViolation` from any other. A
  table with more than one (`event_photo`: `photo_id`, `file`, `seq`) says `ON CONFLICT DO NOTHING`
  with no column. One go in a test seldom shows it: `tests/failover/test_photos.py` sends eight at a
  time a hundred and fifty times over.
- A call that makes a new thing takes the screen's own id for it, so that one sent twice is made once
  (`backend/src/pos/api/once.py`). A call the hub took can still fail at the screen: the answer is lost on
  the way back, or the app hears nothing from the hub's first address and asks its second with the same
  body (`PosApi._send`). The screen cannot tell that from a call that never arrived, and whoever is at it
  taps again. So the body carries `id`, 32 digits and letters a to f as the hub makes its own, the hub
  makes the thing under it, and a call whose id is there already makes nothing and is answered with what
  the first made, as it stands now. The party, the reservation, the note for the shift, the entry of the
  manager's log and the entry of the waste log are made this way (audit of 9 December, finding 3); a punch
  (`punch_id`), a change of points by hand, a text and every step of an order (`op_id`) were already, and
  the text to a waiting party is too (`POST /waitlist/{id}/text`). In
  the app the id belongs to the words typed (`MadeOnce`, `apps/pos_app/lib/made_once.dart`): the same
  words sent again go under the same id until the hub says the thing is made, and other words are another
  thing. A call that only changes a thing that is there (`PUT /waitlist/{id}`) needs none: done twice, it
  leaves what once left.

## Where the audit's reading did not hold

- **The print log's search** of a number typed first was said to crash PostgreSQL (a lookbehind in the
  pattern). PostgreSQL has had lookbehind since 9.6 and the hub runs 16; a test now holds the database to
  the same finds as the hub's memory, and the pattern is as it was.
- **`PrintService._written`** (the last failure written of a job, so that the same one is written once
  a minute) was said to grow without end. Nothing was found that leaves an entry behind: a job's entry
  goes when the job prints, and a job that never prints is one the hub goes on trying. It is swept once
  a minute all the same (an entry whose job printed or is gone), which costs nothing. What the review
  of 30 November did find there was real: the dictionary was changed by two threads without a lock, and
  a clock set back kept a failure from being written again for as long as it was set back.
- **24 stores** opened a pool, not 23.

## The review of 30 November

A second reading of the pull request, point by point. Each was shown with a test that failed first.

- **A late word about a print job.** A relay that told of a failed try after the job had printed, or
  while somebody else held it, was counted: a printed job could be moved to its fallback printer, and
  the print log said "failed" after "printed". Only the one that holds a job can say it failed now.
  What a relay claims is a copy, so the printer and the bytes drawn for it stay together whatever
  becomes of the job meanwhile. A job moved to another printer while its line was about to write it is
  not written to the old one (`write(..., at=)` answers `"moved"`). A job the hub forgot between two
  looks answers 404.
- **Three more reads of a setting** were on the server's loop (the menu editor's check of who is asking,
  a hub key's slot, the printers looked for on the network). They are on a thread.
- **A dish sold down to nothing** changed this hub's board before the database knew, and a database that
  refused left the board saying what was never written. The database is written first.
- **The count of a map service could go below nothing**: an asking given back to a count that never had
  it (counted in memory while the database was away) left -1, which the location's other hub read as
  room to ask it does not have. It stops at nothing, in memory and in the database. The review's own
  SQL for it would have lost every giving back (it held the figure that is added at nothing, not the
  sum), and was not used.
- **Order numbers after a standby takes over**: see "The database". What was still open here (a hub
  that was in charge, became a standby and is in charge again without one refused write in between kept
  its own count) is closed by migration 3: the count is the database's, and no hub's.
- **An order's view in the store in memory** (tests and a laptop; PostgreSQL reads both in one query)
  could be kept under the stamp of a newer arrival than it held. Both are read under the lock.
- **Stopping**: see above. Awaiting a cancelled watcher does not wait for a read it has on a thread;
  that read ends by itself and touches nothing the stop gives up before it is over.
- **Printing**: failures are written under a lock, and by a clock that may be set back (set back, it
  wrote nothing more of a printer that went on failing until it had caught up); a step that fails in a
  new way is written at once; the retry loop started from two places at once is one loop (there were
  two, and one could never be stopped). On paper: spaces past the edge at the end of a line are no empty
  line below, one character too wide for the paper is no empty strip before it, and a drawn line that
  begins with more spaces than the paper is wide loses them.
- **The map services** are exchanged whole when a key changes: nobody is told the first two without the
  others, and `traffic` looks at one list. A service whose connection is closed says `unreachable` like
  any that cannot be reached, where it raised an error nobody caught; a push through a closed sender
  comes back as one that did not go.
- **Three small ones**: no wait for a printer runs past the end of the job's time; an online order the
  database could not take is written down by the next round also when GloriaFood does not answer in it;
  an order whose promised time was `true` is not texted that it runs late when it is given a time.

Where the review's reading did not hold: the board of sold-out dishes could not be made to raise "changed
size during iteration" in `eighty_sixed()` or `counts()` on the Python the hub runs (near 200,000 reads
against 290,000 writes, none failed; each is one step of the interpreter). It is exchanged whole all the
same, which holds on any Python. And `if self._unwritten:` as the review wrote it tried an order twice
in one round, against two tests that were here; what is held is tried once a round.

## Not tried for real

Everything above was tried against stand-ins: no real PBX, Apple, GloriaFood, Shipday, Twilio, Cloudflare
or map service was asked. The image was not built here (CI builds it).
