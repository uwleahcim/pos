# The waitlist

The parties waiting for a table, in the order they came: a name, how many they are, the wait they were
told, and a phone number or a note when there is one. The wait counts up beside each name and turns amber,
then red, as the time they were told comes up. When their table is free, one tap can text them that it is
ready, and **Seat** brings up the floor map and the next table tapped is theirs, with the guests already
filled in.

Since 17 November 2026 (the Toast comparison, row 14); the text since January 2027. Hub and app; nothing to
turn on, but for the text, which needs the restaurant's Twilio account (`texts.md`).

## Where it is

On the orders screen, in the row at the top: the button with the group of people (`home-screen.md`). A number on it says how
many parties are waiting. The number turns amber when a party's time is nearly up and red once one has
waited longer than it was told, so the whole floor sees it without opening the list.

- **Every screen** has the button, a phone too, whether anybody is waiting or not. (Until December 2026 a
  server's phone had it only while a party waited: it came with the first party and went with the last,
  and the switch beside it moved over each time, which `nothing-shifts.md` rules out.)
- The tile **Waitlist** under **More** is there on every screen as well, and says how many are waiting.

Anyone signed in can open the list, add a party and seat one. No PIN is asked: on a busy night whoever is
at the door keeps it.

**Reservations**, at the top right of the list, opens the reservation book (`reservations.md`): the tables
booked for today and the days ahead. The book has **Waitlist** at its top right, to come back.

**Booked tables are on the button and on the list too.** A second, square number at the bottom left of the
button counts the tables booked for today that are still to come, amber when one is near its time and red
when one is past it. At the top of the list a row says how many and which is next ("5 booked tables to
come", "Next at 18:30: Chen, 4 guests · table A8"), and a tap on it opens the book. With nothing booked for
today neither shows (`reservations.md`, "On the waitlist's button").

## Adding a party

**Add party**, at the bottom of the list.

- **Name.** It cannot be left empty, and takes 24 letters.
- **How many guests.** A tap on 1 to 6 or 8, or minus and plus for any number up to 60. It starts at 2.
- **Wait told.** No time, or 5, 10, 15, 20, 30, 45 minutes, 1 hour, 1 hour 30. It starts at no time. Once a
  few parties have sat down tonight, one of the waits has an outline: the wait the hub suggests (below).
- **Phone**, if they give one. Seven digits or more; a text goes to ten (the area code with them).
- **Note**: high chair, booth, birthday. 60 letters.

**Add to the list** puts them at the end. The list keeps who added them and when.

## A suggested wait

When a party is added, the hub works out what wait to tell it from how tonight's parties waited. That
wait's button gets an **outline**, and a line under the buttons says why:

> **Suggested: 30 min.** 3 parties of 3 to 4 are ahead, at about 6 min a party tonight.

The line has its room before it comes: the hub answers a moment after the question opens, and the phone
box, the note and the buttons stay where they are when it does (`nothing-shifts.md`, "Under a box"). Only
the first suggestion a device shows after the app was started makes that room.

**It marks; it does not pick.** No wait is told until it is tapped. Left alone, the party is added with no
time told, as before. The host knows what the screen cannot: a big table about to pay, a party that will
take the bar.

How it is worked out:

- **A place in line.** For the last parties that sat down, the hub knows how long each waited and how many
  stood ahead of it when it came. A party that came with two ahead and sat after 18 minutes waited for
  three places, 6 minutes each. Over the last six parties that gives "about 6 min a party tonight".
- **Who is ahead now.** The parties waiting, less the ones marked **Called** or texted that their table is
  ready. The party being added takes the place after them: three ahead is four places, some 24 minutes.
- **The next wait on the buttons.** 24 minutes is told as 30: a table that comes early is forgiven, one
  that comes late is not.
- **Parties of about the same size wait for the same kind of table**, so they are counted together: 1 to 2
  guests, 3 to 4, 5 to 6, 7 or more. Change the guests and the suggestion follows. Until three parties of
  a size have sat down, every size is counted together, and the line says "3 parties are ahead" without a
  size.
- **Somebody ahead who has waited longer.** If the pace says 15 minutes and a party of that size ahead has
  already waited 41, the wait is at least theirs: "A party of 3 to 4 ahead has waited 41 min already."
  Only a party of the same size counts for this: eight guests waiting an hour for the one large table do
  not make the wait for a table for two an hour.
- **Past the longest button**, the top one is outlined and the line says the figure: "1 h 30 or more
  (about 1 h 50)".

Nothing is suggested, and the question looks as it always did:

- until two parties have sat down off the list in the last two hours (lunch says nothing of dinner);
- for a party that is only being changed: its wait was told when it came;
- with the hub away, or a hub that is not updated.

**Keep the list tidy and the suggestion is better.** A party that left and was never taken off still
counts as ahead, and its long wait pulls the suggestion up. **Left** or **No-show** puts it right.

The suggestion is a reading of tonight's list and nothing more: it knows nothing of the tables, the
kitchen or the reservations to come, and it is not kept. Nothing of it is sent to the guest.

## Reading the list

Each party is a row: how many they are in the square, the name, and under it how long they have waited so
far, what they were told ("told 20 min", or "no time told"), the guest's tags and the note.

**The tags** are the ones a manager put on that guest in the guest list ("VIP", "Friend of the house"),
shown as small labels (`guest-list.md`, "Where the tags show"). The list knows the guest by the **phone
number** typed for the party, so a party added without a number shows none. They are only read here.

**The bonus that is due the guest** stands after the tags, where you set a bonus for coming back or for a
first visit: "+50 pts for coming back", or "+50 pts for a first visit" for a number that is new, so the
host can say it at the door (`points.md`, "The bonus in the host's book"). It is the count the check
says once the party sits. None for a party added without a number, or while no bonus is set.

- **The wait is plain** while there is time.
- **Amber** in the last 5 minutes before the time they were told.
- **Red** from that time on.
- A party that was told no time is never coloured: nothing was promised.

The minutes count on their own, by the hub's clock, so every screen shows the same wait. The top of the
screen says how the list adds up: "4 parties · 14 guests".

**Beside the name** stands what became of the text that their table is ready, or what the guest answered
([A text when the table is ready](#a-text-when-the-table-is-ready)). It is on the name's own line, so a row
is as tall with it as without.

**While the list is read** the screen shows the mark every reading screen shows, and says nothing it does
not know. **Nobody is waiting.** stands in the middle of the screen once the hub has said so.

**With no hub answering** the screen shows the list as this device last read it, and the bar says that it
may be behind. A device that has no list from before says **The waitlist could not be read.** with **Try
again**, and its bar says that the list is kept on the hub; the list comes by itself when the hub is back.
A hub that answers and will not give the list is heard in its own words, in the middle of the screen or, with
a list up, in the bar (`one-look.md`, "A place the hub could not fill").

## A party's buttons

A tap on a row opens the party: when they came, how long they have waited, who added them, the phone
number, the guest's tags under it, the bonus that is due them in full ("50 points for coming back, on the
next check they pay") and the note, over a grid of buttons.

- **Seat**: the same as the Seat button on the row (below).
- **Called**: they were told their table is ready, by voice or by phone. The row then says "called just
  now", "called 3 min ago", so the next person at the door knows not to call them twice. The button becomes
  **Not called**, to take the mark off. Nothing is sent to the guest: it is a mark for the staff.
- **Change**: the name, the guests, the wait told, the phone, the note. The party keeps its place, and the
  wait still counts from when they came.
- **Left**: they gave up waiting.
- **No-show**: they were called and nobody came.
- **Tags**: put a tag on this guest, or take one off ("VIP"). It asks for the PIN of somebody who may see
  the guest list, a manager unless the owner handed it out, then opens the box of tag buttons. The button
  is there when the party gave a phone number. The guest need not have ordered (`guest-list.md`, "From a
  reservation or the waitlist"). The party keeps its place and its wait. A guest tagged here who has not
  ordered yet is in the guest list from then on, under the party's name.
- **Table ready**, the last of them: texts the guest, as the button on the row does (below). Once they were
  texted it is **Text again**.

Left and No-show take the party off the list. The bar at the bottom says so with **Put back**, for the tap
that was a slip. It works from the floor map too, as long as the bar is up.

## A text when the table is ready

Since January 2027 (the Toast comparison). A party that left a number has **Table ready** beside Seat; on a
phone it is the sign alone, a phone with an arrow out of it. One tap texts the guest:

> Hi Chen, your table at China Sky is ready. Please see the host. Need a few more minutes? Reply to this
> text.

The first text a number ever gets from the restaurant says under that: "Reply STOP to opt out."

- **Undo.** The bar at the bottom shows the words as they go out, with **Undo** beside them for five
  seconds. The hub holds the text for seven before it goes, so what the bar offers can still be done. A text
  taken back was never sent and is in no conversation, and the next tap sends another. Undo works from the
  floor map too, and for a party that was seated meanwhile. Too late, it says "The text has gone already."
- **Look at the name in those words.** It is the party's as it was typed, so a guest down as "Chen red coat"
  reads that. Undo, **Change** the name (what the coat looks like goes in the note), and tap again.
- **The row then says what became of it**, beside the name: "text going out", "text sent 3 min ago",
  "text sent 3 min ago · delivered" (or "read", where the guest's phone says so). Where the row has less
  room it says it shorter ("text 3 min"), and beside a long name on a phone not at all. The party's own
  line, when it is opened, says it in full with the time: "Ready text delivered 18:57".
- **The button is lit from then on, and opens the conversation** with that guest (`text-inbox.md`). It says
  **Texts** where there is room for a word. A second tap by mistake texts nobody twice, and neither does
  another host at another screen: theirs says "Chen was texted already". **Text again**, among the opened
  party's buttons, sends one more.
- **A text that did not go** is said in red, with the reason ("text not sent: that number is no mobile
  number"). It told nobody, so the button is **Table ready** again: call them, or put the number right with
  **Change** and tap once more. The reasons are those of every text (`texts.md`, "When a text does not go").

**What the guest answers** stands beside the name in place of that, in quotes ("Be there in 5 minutes"), and
the button carries how many of their texts nobody has read. While it does, a tap opens the conversation and
sends nothing: what they wrote is read first, even by a host who meant to tell them that the table is ready.
The answer box is there. It is the same conversation as under **Texts** on the home screen, whose count says
it to everybody else.

**A guest who answered STOP** gets no text. The row says "answered STOP", and the button only opens the
conversation. Call them by voice.

**What it does not do:**

- **It is never sent by itself.** Somebody taps for one party at a time: the hub does not know which table
  is free, and a guest called too early stands at the door.
- **It does not mark the party Called.** That stays the mark for a call by voice, and a party can have both.
  For the wait that is suggested to the next party a texted one counts as told all the same. One whose text
  did not go does not.
- **It takes nobody off the list**, and the wait counts on until they are seated. Nor does seating them stop
  a text that was tapped a moment before: a host may mark the table as theirs first and text them in to it.

**Who may.** Whoever holds **Text with customers** (`roles.md`): to start the hosts, servers, bartenders and
cashiers, a manager and an owner. Anybody else sees on the row that a party was texted and what became of
it, and has no button and nothing of what the guest wrote.

**Where the button is missing**: the hub has no Twilio account yet, or the party left no number a text can go
to (ten digits). With no hub answering a tap says so; the same tap again once the hub is back is the same
text, and the guest gets one.

**Before the first evening with it**: ask "May we text you when it is ready?" as the number is taken. And
look at the registration of the restaurant's number at Twilio (`texts.md`, "Setting it up"): made for order
updates alone, it should cover a notice like this one too, or the phone companies may filter it. Twilio calls
that use Customer Care, and a Low Volume Mixed campaign covers it as well. Twilio bills each as it bills
every text: this one is a single part, and two with a name in Chinese characters.

## Seating a party

**Seat**, on the row or among the party's buttons. The floor map comes up with a strip across the top
("Seating Chen, party of 4. Tap their table."), and the next table tapped is theirs. **Cancel** on the
strip, or going to the list of checks, calls it off: the party is still waiting.

- **A free table** is theirs at the tap when a server, a bartender or a manager seats them: the check opens
  counting the party as the list has it, and nothing is asked (`order-details.md`). A host is asked whose
  table it is, with the guests already filled in ("Seat Chen at A8", 4 guests), and stays on the floor map
  for the next party (`table-servers.md`); a manager who holds the table down is asked the same.
- **A table that is seated** asks whether the party joins it: "Does Chen, party of 4 join the table? Its
  check then counts 8 guests." **Join A7** adds their guests to that table's check; no second check is
  opened. For a table of their own, tap a free one.
- **A table that somebody else seated a moment ago**, before this screen's map could show it, asks the same
  ("A7 was just seated"), and the party stays on the list until it is answered (`one-tap-one-check.md`, "A
  party from the list").
- Where the location turned **Guests and seats** off (`location-settings.md`, "Guests and seats") the
  check counts no guests, so neither question speaks of them: a free table tapped is the party's at once
  (a host or a manager is asked whose table it is), and a seated one asks only "Does Chen join the
  table?". The list keeps the party's size as it was told.

The party goes off the list, and the list keeps the table, who seated them and how long they waited.

**The name, the note and the guest's tags go to the table with them.** The check that opens for the party,
or the check of the table they join, says in the strip under the app bar whose party it is, the tags their
number carries ("VIP") and the party's note ("High chair"), for whoever serves the table. So a note
written here is read by the server: write what the staff may read. The number is not shown, everything
stays on the list, and nothing is written onto the check (`guest-list.md`, "At the table"). A note that
names an allergy tells the kitchen nothing: the server marks it with the **Allergy** chip on the check
(`allergies.md`). **Put back** takes the party off the check again.

**On the floor map the table then says whose it is**: the party's name, with a small star before it when
the guest carries a tag (`guest-list.md`, "On the floor map"). **The list of checks says the name too**,
after the table ("Table A7 · Chen"), and its search box finds the check by it (`finding-checks.md`,
"Whose table it is").

**Two tables put together into one check**: the party goes over with its dishes, so the check that is
kept says whose it is, with whoever was seated there already. The list notes which check the party sits
on now, and still says the table it first sat down at (`guest-list.md`, "When two tables are put
together").

**A party that left a phone number counts in the guest list** once it is seated and its check has a dish
on it: it came in and ordered. With one party at the table the check's money counts for it too; with
several, for the one a tap on the check says pays. A party with no number is not in that list.
The hub notes this beside the check, and nothing is written on the check (`guest-list.md`, "Every guest
of a check").

Two screens seating the same party: the first table counts. The second screen says "Chen was already
seated at B5. The list keeps that table." That holds when the two taps come in the same moment too, and
for every other pair (called and seated, seated and left): the hub reads a party, decides and writes it as
one step, one host at a time (`as_one_step` in `backend/src/pos/waitlist.py`), so the second host is
answered by what the first one did. Before 25 December 2026 both could be told yes, and the list kept
whichever wrote last.

## Earlier tonight

Under the waiting parties: **Earlier tonight**, with how many were seated and how many left, and how long
the seated ones waited on average ("Seated after 20 min on average"). A tap opens the rows, the last to go
first: "Seated at B5 · after 20 min · Holly", "No-show · after 45 min · Holly".

**Put back** on a row returns the party to the place it had, with its wait still counting from when it
came. For a party that was seated by mistake, the check opened at the table stays as it is: close or void
it as any check opened by mistake.

## Good to know

- **The list is tonight's.** A night ends at 4 AM, like the day's report. The next night starts empty.
- **Names and numbers are not kept.** When the next night's first party is added, the names, phone numbers
  and notes of the nights before are taken off the hub. How many they were, how long they waited and how it
  ended stay, for a report of waits later.
- **A guest who was texted has a conversation**, under Texts, and that is kept with its number and the name
  the party had, like every conversation (`text-inbox.md`, "What the hub keeps"). Nothing of the text is
  written on the party: what the list says of it is read from the conversation each time. So a number that
  is put right with **Change** reads as not texted.
- **A guest's tags are not written into the list.** They are read from the guest list each time the
  waitlist is, by the party's number, and a tag a manager puts on or takes off shows at once on every
  screen that has the list open.
- **Nor is the bonus that is due them.** The hub reads it each time the waitlist itself is read, for the
  parties still waiting, and keeps nothing (`points.md`, "The bonus in the host's book").
- **A party is not a check and not a sale.** Nothing on the list is in the sales, the day's report or the
  guest list. The check opened when a party sits down is a table's check like any other.
- **The list is kept on the hub.** With the hub away the screen shows the list as it was last read and
  says so; adding, changing, texting and taking off wait for the hub. Seating still opens the check at the table,
  and the screen says the list could not be told: take the party off when the hub is back.
- **Sixty parties** can wait at once.
- An app that is not rebuilt has no button. A hub that is not updated: the app shows no button. The same
  holds for **Table ready**: it needs both.

## Not built

- **A text that goes by itself** when a table is cleared, or one that says the table is soon ready. Words of
  your own in it, and the text in Chinese: the list does not know what a party reads.
- **Reading the guest's answer.** Somebody reads it: "we left" takes nobody off the list, and CANCEL is a
  word the phone companies take for STOP, so the text does not ask for it.
- A text for a reservation (`reservations.md`).
- Dragging a party onto a table (it is Seat, then a tap on the table).
- A suggested wait that knows the tables: which are about to pay, which are booked. The suggestion goes by
  how tonight's parties waited.
- A report of how the waits told compared with the waits that came.
- The party's name on the check or on the table (the guest's tags are on the check).
- A report of waits over many days.
- A booked party on this list: reservations have their own book (`reservations.md`), one tap from here.
- Waitlist guests going onto the guest list by themselves (a guest who was tagged from the waitlist is
  listed; one who was not is not). Tags for a party that left or gave no phone number.

## For developers

- What the calls answer is written down as types (`backend/src/pos/api/answers/host.py`: `Tonight`,
  `PartyChanged`, `PartyTexted`, `WaitSuggestions`), and every test that reads one holds it to them
  (`answers.md`).
- Hub: `backend/src/pos/waitlist.py` (`Waitlist`, `Party`, `WaitStore`, `PgWaitStore` with the table
  `waitlist_party`; the rules, the limits and `tonight()`), `backend/src/pos/api/waitlist.py`
  (`GET /waitlist`, `POST /waitlist`, `PUT /waitlist/{id}`, `POST /waitlist/{id}/called`, `/seat`, `/left`,
  `/back`; each takes `staff_id`, answers the whole list with the party changed under `party`, and tells
  the change feed `waitlist`). `POST /waitlist` takes `id` too, the screen's own name for the party: sent
  twice (no answer came the first time), the party is on the list once, and the second answer is the
  list with the party as it stands (`pos.api.once`, `hub-reliability.md`).
  Refusals: 404 `unknown_staff`, `unknown_party`, `unknown_table`; 409
  `too_many`, `not_waiting`; 422 `no_name`, `long_text`, `bad_size`, `bad_quote`, `bad_phone`; 503
  `read_only`. The answer carries no clock, so an unchanged list is a 304; `due_ms` and `amber_ms` are
  stamped by the hub and the app counts against `PosApi.nowMs()`. Every party in an answer carries `tags`:
  the tags its number carries in the guest list, put on as the answer is made (`tagged`, with
  `pos.guest_tags.with_tags`) and stored nowhere; `guest-list.md` has the rest. With `bonus=true` in the
  address, on the read and on every change, each party still waiting also says `back_due` and
  `first_due` (`due`, with `pos.api.seated.with_dues`); without it the answer is what it was
  (`points.md`, "The bonus in the host's book").
- **The text**: `backend/src/pos/api/party_texts.py` joins the list and the conversations, which do not know
  of each other (`module-map.md`): `send_ready`, `take_back`, `with_texts`, `as_called`, with `HELD` (how
  long the hub holds it) and `OFFERED` (how long a screen offers Undo). `POST /waitlist/{id}/text`
  `{staff_id, on, again, id}` answers the list with the party, and `held`: `id`, `words` and `seconds` of the
  text while it can be taken back, null otherwise. `on: false` takes the text `id` back. 403 `not_allowed`
  without the power `texts`; 409 `no_service`, `stopped`, `already_sent`; 422 `no_number`. A party's text is
  the newest of the kind `table` to its number since it came (`pos.messaging.table_text` words it), and every
  waiting party in an answer has `text`: null where none can go to it, else `can`, `stopped`, `state`,
  `at_ms`, `said`, `wrote` (the guest's newest text) and `unread`. Without the power `can` is false and
  nothing the guest wrote is said; who asks is known by the token of their sign-in, which the app sends with
  the read too. The change feed tells `texts` when one went, was delivered, or an answer came. The line that
  holds a text back is the messenger's (`TwilioMessenger.deliver(..., after=)`, `take_back`), and a hub that
  stops meanwhile marks it not sent, like every text in its line.
- The suggested wait: `pos.waitlist.suggestions` (the rule, with `SIZE_BANDS`, `SUGGEST_LAST`,
  `SUGGEST_WITHIN_MIN`, `SUGGEST_LIKE_NEEDS`, `SUGGEST_NEEDS`) and `GET /waitlist/suggest`, which answers
  `suggest`: a row for each band of sizes the list says enough about, with `from`, `to`, `minutes`,
  `about_minutes`, `by` (`pace` or `longest`), `ahead`, `each_minutes`, `longest_minutes`, `seated`, `like`.
  It reads the clock, so it is its own call and not part of the list (which must stay a 304 while nobody
  changes it); it names nobody and changes nothing. App: `WaitSuggestion`, `WaitSuggestions`
  (`lib/waitlist.dart`), `PosApi.waitSuggestions` (empty from an older hub, which answers 405, and with no
  hub), asked once by `PartyDialog` when a new party's question opens.
- App: `lib/waitlist.dart` (`Waitlist`, `WaitParty`, `WaitCounts`, `waitWords`),
  `lib/screens/waitlist_screen.dart` (`WaitlistScreen`, pops a `SeatParty`, or an `OpenReservations` for
  the reservation book),
  `lib/screens/party_dialog.dart` (`PartyDialog`, which names a new party with `MadeOnce`, so Add tapped
  again after no answer came is the same party), `PosApi.waitlist`, `addParty`, `changeParty`,
  `partyCalled`, `textParty`, `takePartyTextBack`, `seatParty`, `partyLeft`, `partyBack`;
  `LiveChange.waitlist`; for the text `lib/party_text.dart` (`PartyText`, `TextHeld`, `PartyTexted`) and
  `lib/screens/party_text.dart` (`PartyName`, `PartyTextButton`, `partyTextLine`, `sayTexted`,
  `takeTextBack`); in
  `lib/screens/orders_screen.dart` the button (`orders/view.dart`), `_seatingParty`, `_seatPartyAt` and
  `_partySeated` (`orders/seating.dart`).
- Tests: `backend/tests/test_waitlist.py`, `backend/tests/test_wait_suggest.py`,
  `apps/pos_app/test/waitlist_test.dart`, `apps/pos_app/test/wait_suggest_test.dart`; the text in
  `backend/tests/test_table_text.py` and `apps/pos_app/test/table_text_test.dart`; the tags in
  `backend/tests/orders/test_guest_tags.py` and `apps/pos_app/test/guest_tags_host_test.dart`.
