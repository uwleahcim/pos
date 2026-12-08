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

## For whoever changes the home screen

- Something new that a **tap** opens a check with goes through `_oneTap` (the table's id with it when it
  is a table on the map), and anything it awaits before the check's screen is pushed is covered. `_open`
  says when the screen goes up (`_tapSeenTo`).
- What opens a check **without a tap** (a call, a screen that was left with an order to open) calls `_open`
  as before.
- `test/repeat_taps_test.dart` has a pretend hub behind a slow wire (`Wire`), and counts the checks made and
  the screens up, the ones under another screen too (`checkScreens`).

## Not done here

The wait itself is still there: a check's screen comes up only once the hub has said how tables are taken
here, or has not answered for two seconds. Opening with what the screen already knows, and asking again only
when the hub said something changed, would take the wait away on a slow hub; it is not part of this change.
