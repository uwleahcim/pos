# How much fits

The owner, 2026-10-29: "device screen space is a premium".

A list that somebody looks down during a rush shows as many of its rows as can still be read and touched,
and a wide screen is given more of them, not bigger ones. This page says how tall the rows are, where
they stand side by side, and what was left as it was.

## A row of a list

A check in the list of checks, a party on the waitlist and a booked table are each one row, made of one
widget, `RowCard` (`lib/screens/row_card.dart`): a soft card with a badge at its front (the check's number
or table, how many guests), a name, a line under it, and what stands at its end (the row's next step, or an
arrow).

- **60 high, 6 apart.** A row whose name and line fit on one line each is `RowCard.minHeight` tall, and
  the next one starts `RowCard.gap` under it. The badge is 40.
- **What stands at the end is a whole thing to touch.** Ready, Out, Picked up and Seat keep the 48 that a
  finger needs. That is what sets the 60: a shorter row would have a shorter button.
- **Nothing is cut short to make a row fit.** A row whose words take two or three lines grows by those
  lines: a check's name, its address, what a booked table is told. (The name of a party and of a booked
  table stays on one line, as it did before, and a name longer than the row ends in three dots.)
- **Every row says what it said before.** The same words, in the same order, on a phone and on a tablet.
- **On a small phone with large type the step goes under the words.** Where a wide button would leave the
  words less than 96 across (more with larger type, as much as the type is larger), it stands under them,
  at the row's end, and the words have the whole width. Nothing is made smaller to fit.

## Checks stand two side by side on a wide screen

From 840 across (`expandedOrUp`, the width from which the settings show two panes) the list of checks has
two columns.

- **Read across, then down.** The first check is top left, the second beside it, the third under the
  first. The order is the one a phone shows from top to bottom.
- **Two rows side by side are one height**, the taller one's, so the next pair starts on one line.
- **A check with nothing beside it** is as wide as the others, not as wide as the screen.
- **When a check closes, the ones after it each move up one place**, which for every second one is a step
  to the side. A list on a phone moves the same checks, each one row up.

The waitlist and the book of reservations stay one column on every screen. They are read in order (who is
next, which table is booked first), and both already keep to a column 720 wide on a tablet.

## What it comes to

Counted on pictures of a busy evening (24 open checks, 9 parties waiting), a phone of 390 by 844 and a
tablet of 1180 by 820:

| | before | now |
|---|---|---|
| Checks on a phone | 7 | 10 |
| Checks on a tablet | 7 | 22 |
| Parties waiting, on a phone | 8 | 9 |

## What is tested

`apps/pos_app/test/how_much_fits_test.dart`: a row's height and the gap to the next; what stands at its end
is 48 high and in the middle of the row; a row whose words wrap grows and cuts nothing; the step under the
words on a small phone with large type, and beside them on a phone of the usual size; the same row for a
party that waits and for a booked table; all three lists on a small phone with large type; one column at
839 across and two at 840, in the same order, with rows side by side of one height; and a tap on either
column.
