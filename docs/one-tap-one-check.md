# One tap, one check

The owner's report, 2026-12-08, in his words:

> Notice recently that the connection to the hub isn't stable with noticeable lag. This is resulting in
> some bugs. For example clicking on an empty table opens a new check. However, if the hub connection isn't
> working and someone taps the empty table multiple times, it results in opening multiple checks for the
> table.

## What went wrong

A tap that opens a check asks the hub a few things before the check is on the screen: whether tables have
seats here, who takes tables (when a host or a manager taps), and the courses. On a hub that answers in a
blink nobody sees that. On one that takes a second over each answer, the map stayed as it was for two
seconds or more, with nothing to say that the tap was taken, and every table on it could still be tapped.

Each tap started over from the beginning, on its own:

- **A free table tapped again** opened another check for it, each with an id of its own, and put a check's
  screen over the one before. Four taps were four checks at one table and four screens to go back through.
- For a moment the map even showed the table as free again after its check was made: once the hub has taken
  a new check the map no longer draws it as one of this screen's own, and it has not read the floor again
  yet. A tap in that moment made a second check too.
- A **seated table**, a **check in the list** or **Tab** tapped twice put two screens up, one over the
  other, for the same check (or for two tabs).
- A **table held down** twice asked its question twice.

## What happens now

**One tap that opens a check is seen to at a time** (`_oneTap` in `lib/screens/orders/checks.dart`). From
the tap until its check is on the screen, or until nothing came of it (a host pressed Cancel, a table was
only picked up to be moved), a tap on the same table, on another table, on a check in the list, on Tab or on
To go does nothing. Then the next tap counts as before.

**The table that was tapped stands out meanwhile**: its edge is drawn the way a table being moved is
(`FloorView.opening`). It is the table's own edge, so nothing is added to the screen and nothing moves
(`nothing-shifts.md`). Whoever tapped sees that the tap was taken, which is what they tapped again to find
out.

**Only taps wait their turn.** A call that is picked up still opens the caller's order whatever else is
opening (`lib/screens/orders/calls.dart`): the phone is not a second tap.

A double tap on anything else in the app is in [a-second-tap.md](a-second-tap.md): what came up under the finger takes
no tap in its first 0.3 seconds, and a box that asks the hub something first opens once.

## Two screens, one table

One screen can stop its own second tap. It cannot stop another screen's. A floor map is as old as its last
reading, and on a link that lags it shows a table free that somebody at another screen opened a few seconds
ago. A tap there made a second check for the table, and nobody had asked for one. The hub is the one that
knows, so the hub decides.

**The screen says what it saw.** The check a screen opens by a tap on a table its map showed free carries
`free: true` (`createOp(..., free: true)` in `lib/order_ops.dart`). That is the screen's word about the tap
and nothing of the order: the hub reads it and does not keep it in the log
([operations.md](operations.md)).

**The hub opens no second check for such a tap** (`backend/src/pos/orders/free_table.py`). When the table
has an open check, the new one is not stored. Its entry of `refused` says `table_taken` and names the check
the table has (`order_id`), the first opened where there are several, which is the one the map lists
first. Asking whether the table has a check and storing the new one are one step under a lock, so two
screens that tap the same free table in the same moment are not both told it is theirs.

A table may well have two checks, and still gets them: "New check at this table", a tab seated beside a
party, a table moved onto a seated one. None of those says `free`, and each is stored as it always was.

**Nothing rung in is lost over it**, which is why the rule is narrow:

| Refused | Stored as before |
| --- | --- |
| a new check that comes alone, by a tap on a table the map showed free, when the table has an open check | the same check sent together with what was rung in on it (a screen that had no hub for a while): the table has two checks, and the map says so |
| | a check the hub has heard of already |
| | a to-go order and a bar tab, which are at no table |
| | any check that does not say `free`: an app from before this change says it of none |

**The screen shows the check the table has** in place of the one it made. Whoever tapped sees the table's
check come up as if their map had been right, and nothing is said of a refusal. It depends on where the
screen is when the hub's answer comes (`Outbox.willOpen`, `Outbox.tableHas`):

- **before the new check's screen is up** (the usual case: the hub answers while the tap is still asking
  how tables are taken here): the home screen puts up the table's check, and the new one is never seen;
- **once the new check's screen is up and nothing is rung in**: that screen gives way (`TableTaken`) and
  the home screen puts up the table's check in its place;
- **something is rung in on the new check already**, or **something is open over its screen** (a dish
  being chosen): nothing is closed under a finger and nothing rung in is dropped. The check is sent again
  as one that was asked for (without `free`), and the table has two checks, as it would have had before.
  Dishes can be moved to the other check, or the checks merged, the usual way.

A host who seats a party **for a server** stays on the floor and is shown no check, so there the hub's
words are said the way every operation the hub does not take is said: "Not added to Table A1: This table
already has an open check." in the line at the foot of the screen, and in the status window until it is
dismissed (`docs/outbox.md`, "What a hub did not add").

### A party from the list

A party seated from the waitlist or the reservation book at a table the map shows free says `free` too. When
the hub answers that the table has a check already, whoever seats the party is asked what a table that is
seated always asks:

> **A8 was just seated**
> Does Garcia, party of 2, join the table? Its check then counts 4 guests. For a table of their own, tap a
> free one.

**Join A8** adds the guests to that table's check, as many as they turned out to be at the door. **Cancel**
leaves the party being seated: the map now shows A8 seated, and the next table tapped is theirs. Until this
was built (after the shift test of 2026-12-25) two hosts who seated two parties at one table in the same
moment got two checks there, and neither was told.

- **The list hears that a party sat down once the hub has taken their check**, not before: a party that is
  being asked about is still waiting.
- **A host who gives the table to a server** sees the table outlined until the hub has answered, then
  "A8 is Amy's" or the question. With no hub in reach nothing is waited for: the table is said to be Amy's at
  once, as before, and what a hub says of it later is said in the line at the foot of the screen.
- **A server who takes the table** has its check on the screen at once, and it gives way to the question.
  With something rung in on it already, or something open over it, it is opened after all, as the table's
  second, and the list is told that the party sits there.
- A tab that sits down, and a table moved to another, ask nothing in that moment: both land there, and the map
  shows two checks.

(`_seatPartyAt`, `_seatedMeanwhile` and `_joins` in `lib/screens/orders/seating.dart`;
`test/party_table_taken_test.dart`.)

**Older hubs and older apps.** A hub from before this change does not know `free`, leaves it out and opens
the check, as it always did. An app from before this change never says `free`, and the hub opens whatever
it sends. So the order of updating does not matter, and the rule holds once both are updated.

**One hub.** The lock is one hub's. Two hubs that each took a tap while they could not see each other both
have a check for the table once they do, as before ([architecture.html](architecture.html)).

## For whoever changes the home screen

- Something new that a **tap** opens a check with goes through `_oneTap` (the table's id with it when it
  is a table on the map), and anything it awaits before the check's screen is pushed is covered. `_open`
  says when the screen goes up (`_tapSeenTo`).
- What opens a check **without a tap** (a call, a screen that was left with an order to open) calls `_open`
  as before.
- `test/repeat_taps_test.dart` has a pretend hub behind a slow wire (`Wire`), and counts the checks made and
  the screens up, the ones under another screen too (`checkScreens`).
- Only a tap on a table **the map shows free** says `free`: a walk-in's (`_tapped` in
  `lib/screens/orders/tables.dart`) and a party's off a list (`_seatPartyAt`).
  A new way to open a check at a table that somebody chose to have a second check at says nothing of it.
  The pretend hub refuses as a hub does once a test says which check a table has (`Hub.seatedSince` in
  `test/hub.dart`); `test/table_taken_test.dart` has each of the moments above, and
  `backend/tests/orders/test_free_table.py` the hub's rule.

## Not done here

The wait itself is still there: a check's screen comes up only once the hub has said how tables are taken
here, or has not answered for two seconds. Opening with what the screen already knows, and asking again only
when the hub said something changed, would take the wait away on a slow hub; it is not part of this change.
