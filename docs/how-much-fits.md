# How much fits

The owner, 2026-10-29: "device screen space is a premium".

A list that somebody looks down during a rush shows as many of its rows as can still be read and touched,
and a wide screen is given more of them, not bigger ones. This page says how tall the rows and the tiles
are, where they stand side by side, and what was left as it was.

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

## A category's tile is short where a grid holds categories alone

The menu opens on its categories. A category's tile says a name and how many dishes it has; a dish's tile
says a name, a price, how many are on the check and how many are left. So a category's tile is 72 high
where a dish's is as tall as its width asks (a dish's tile is 1.55 times as wide as tall).

- **As wide as a dish's tile, on every screen.** The grid has as many tiles across as before, on a phone,
  an iPad and a Mac, so a category stands where it stood. Only its height changed.
- **The dish tiles keep their size**, and so do the tiles of a dish's sizes and choices.
- **A grid that holds dishes as well keeps a dish's height for every tile**: a menu of one category, which
  shows that category's dishes at the top (`docs/menus.md`), and a category that holds categories and
  dishes of its own. Tiles of two heights never stand in one grid.
- **A category that holds only categories** shows them short as well, and they are the same tiles when one
  of them is opened and they go to the top.
- **With larger type the tile is taller** by as much as the type is larger, and never taller than a
  dish's.
- **A name takes two lines at the most**, with the count of dishes under it.
- **An open category keeps its tile's size**, with the way back on it, and the categories fold away only
  as far as the dishes under them need. With shorter tiles they fold less: on a phone ten of them stay in
  view over an open category where six did.

## What it comes to

Counted on pictures of a busy evening (24 open checks, 9 parties waiting, the restaurant's own 27
categories), a phone of 390 by 844 and a tablet of 1180 by 820:

| | before | now |
|---|---|---|
| Checks on a phone | 7 | 10 |
| Checks on a tablet | 7 | 22 |
| Parties waiting, on a phone | 8 | 9 |
| Categories on a phone, before scrolling | 10 | 14 |
| Categories on a tablet, before scrolling | 16 | all 27 |

## A report's figures

The figures a report opens with are tiles (`reports-look.md`), two across on a phone. A tile is taller
than the line it replaced, so on a phone they are set closer (`FigureTiles`, under 200 across each: less
room around the words and a figure one size smaller) and all eight figures of Sales still stand on the
first screen of a phone of 390 by 844. The Sales card under them starts five lines further down than it
did. On a tablet of 1180 by 820 the eight are two rows of four, and under them the first screen holds the
whole of Sales and the first of the days beside the categories and the kinds of order, where one column 640
wide held the figures and Sales alone.

## The keyboard

The arrows move over short tiles as over tall ones. A category that closes gives the focus back to its
tile, and Down from the search field goes to the first category; either is scrolled into view where its
row had left it.

Until 2026-12-04 such a tile could take the focus without being shown: a grid keeps the tiles just beyond
what it shows ready, and one of those was given the focus and left where it was, out of view. With tall
tiles few rows were that near; with short ones the first row often is, so it was put right in the same
change (`_show` in `lib/screens/menu/motion.dart`). The test is the long menu of
`apps/pos_app/test/keyboard_test.dart`.

## Above a phone's keyboard

A small phone is 568 high. Its keyboard takes 216 of that, and a box that is typed in then has about 300 to
stand in; with the device's type set large its title alone can take a third of that. So **a box that is
typed in scrolls**: the whole of it (`AlertDialog(scrollable: true)`, where the title goes up with the
rest) or its own inside (a `SingleChildScrollView` or a list under the title). As the keyboard rises the
line that was tapped brings itself into sight, whole, and the buttons under it are reached. Until
2026-12-25 eleven boxes did neither. With large type on a small phone the discount amount, a staff tag, a
new text, a shift taken off and a new dish spilled over their own edge: the line or the buttons were cut
off there. The box that asks how many of a dish squeezed its line under the dish's long name until the
figure could not be read.

The box a dish is found in (`DishFinderDialog`) is the one that does neither: its room under the typed-in
line gives way to the keyboard and scrolls by itself (`docs/nothing-shifts.md`, "Under a box").

A list to pick from inside a box says `isExpanded: true` where a name in it can be long (what a discount is
on lists the check's dishes): the list is then as wide as the box and a long name is cut with dots. Without
it the list is as wide as its longest name, and spilled over the box's edge on any phone. A name in such a
list is one line, cut with dots (`overflow: TextOverflow.ellipsis`): a second line has no room to show.

## What a finger needs

A finger needs 44 by 44, whatever is drawn in the button. The sign that takes one off an option
(`ChoiceTile`, the minus in a circle on a picked option that counts) took a finger on 40 by 40, standing 11
in from the tile's right and bottom edges; every other point of the tile adds one more, those two strips
too, so a finger that landed between the sign and the edge added one where it meant to take one off. The
button now stands in the tile's corner, 44 by 44 with the sign in its middle (7 nearer the corner than it
was), and the name beside it has 12 more to stand in.

The arrow that opens the details of a to-go order took a finger on 44 by 30 on a phone and on 40 by 40
beside the name and the number (since 2026-12-25 it is 44 by 44 in both places). Beside the boxes the
button is 44 by 44 and the row is as high as it was. On a phone the line is one slim row of small type,
some 30 high, so that the menu keeps the room, and it stays that slim: the arrow at its end takes a finger
on the strip just under the line as well, 44 across and as far down as makes 44 with the line (`_reach` in
`order_details.dart`). Nothing is drawn there. What is under the line (the top edge of the **Menu** tab, on
a phone) gives up that corner, 44 by 13, and no more. The rule under the line, one point high, takes no
tap, as before.

Three buttons are still smaller than that, each for the room it stands in: the pencil on a bag's banner,
the arrow that folds a strip, and the cross on a picture picked for a text (the picture is 64 across and
opens when tapped).

A button that is only a sign has a name (`tooltip:`, or `semanticLabel:` on the sign where the screen has no
room for a tooltip to show: the phone strip, the sign-in pad, a kitchen screen). A screen reader says it and
a long press shows it. A minus is "One fewer" and a plus "One more" ("One guest fewer", "One guest more"
where guests are counted).

## What is tested

`apps/pos_app/test/under_the_keyboard_test.dart`: on a phone of 320 by 568 with type at 1.3, in the app's
own look, a line is tapped and the keyboard rises frame by frame as a device's does. In five boxes nothing
spills, what is typed is in sight with its frame and nobody scrolled to it, and the buttons are reached;
the two one-line boxes keep the line's height; what a discount is on stays inside its box with a dish of
sixty letters, and "The whole check" stands on one line; the button that takes one off an option is 44 by
44 in its tile's corner with its sign in the middle, takes a finger on the tile's edge, and is not there on
an option with nothing to take off. (A test draws every letter as a square, wider than a device's letters:
words wrap sooner there than on a phone, so the tests are the harder case.) Two scans keep it so: every `AlertDialog` that
holds a line to type in scrolls one of the two ways (the dish finder is the one named exception), and every
`IconButton` has a name.


`apps/pos_app/test/to_go_details_look_test.dart` taps the arrow of a to-go order's details at the middle
and at each corner of the 44 by 44 a finger gets, on a phone, on a small phone with large type (where the
slim line is taller and the strip under it shorter) and on a tablet; taps just outside it, which is a tap
on what is under the line; and holds the slim line at its height.

`apps/pos_app/test/how_much_fits_test.dart`: a row's height and the gap to the next; what stands at its end
is 48 high and in the middle of the row; a row whose words wrap grows and cuts nothing; the step under the
words on a small phone with large type, and beside them on a phone of the usual size; the same row for a
party that waits and for a booked table; all three lists on a small phone with large type; one column at
839 across and two at 840, in the same order, with rows side by side of one height; a tap on either
column; a category's tile at 72 on a phone, a tablet and a Mac, closed and open, as wide as a dish's; its
height with larger type; a name of two lines over its count; the categories a category holds; a grid that
holds dishes as well; and how many of twenty-seven categories show at once.

Two older tests of the menu (`compact_layout_test.dart`) fold the categories on a screen 420 high where
they used a screen 560 high: with shorter tiles a screen of 560 has room for all of them over two rows of
dishes, so nothing folded there any more.
