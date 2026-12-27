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
- **The board of what is sold out does the same** (since 2026-12-25), though its rows are lines of a box
  and no cards: where a row is less than 208 across in type of the usual size (96 for the dish's name, 16,
  and 96 for **Bring back**; as much more as the type is larger), the button stands under the name and its
  line, at the row's end. That is every phone of 320 across, and one of 360 with large type; a phone of
  390 keeps the button beside the name, in large type too. Before, a dish of eighty letters had 70 across
  on the smallest phone with large type, and "Aromatic" went on as "Aromati" and "c".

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
- **The dish tiles keep their size**, and so do the tiles of a dish's sizes and choices. Where such buttons
  stand in a box or a sheet of their own (the reasons of a void or of an unpaid check, a dish's sizes and
  choices, what goes in the bag, the delivery fees), they grow with larger type as far as two lines of a
  name need (`ChoiceTile.least`, since 2026-12-27): "Left without paying" said "Left" there.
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

**The line that is typed in stays in sight to the end of the keyboard's way** (since 2026-12-27). The
toolkit scrolls it into sight at each step the phone tells of its keyboard, and a box follows the keyboard a
tenth of a second behind. The last of its way came after the last step, so a line at the foot of a box ended
with up to 23 of its height under the box's buttons, and on a phone that tells of the whole keyboard in one
step all of it did. `TypedInSight` (`lib/screens/typed_in_sight.dart`, once around the app) goes by the room
the line scrolls in: when that gets less tall it scrolls on until the line is in sight again. A line that
somebody scrolled away by hand stays where it is.

A list to pick from inside a box says `isExpanded: true` where a name in it can be long (what a discount is
on lists the check's dishes): the list is then as wide as the box and a long name is cut with dots. Without
it the list is as wide as its longest name, and spilled over the box's edge on any phone. A name in such a
list is one line, cut with dots (`overflow: TextOverflow.ellipsis`): a second line has no room to show.

## A sheet from the bottom edge

A list to pick from comes up from the bottom edge: the checks of a table that has several, the printers a
sample can go to, where a text takes a picture from, the tables that need a look. Unless it is told
otherwise the toolkit gives such a sheet nine sixteenths of the screen's height and cuts off what is under
that. An iPhone held sideways is 390 high, so that is 219, and the two checks of a table need about 280 with
**New check at this table** under them: until 2026-12-27 that row could not be seen whole there, and no
finger could bring it up.

- **A sheet is as tall as what it holds**, up to the whole height of the screen (`isScrollControlled: true`),
  and stays under the clock at the top and clear of a phone's camera (`useSafeArea: true`).
- **What does not fit then scrolls**: its rows stand in a `SingleChildScrollView` or a list.
- **One that can be long leaves some of the screen over it**, so that a tap there puts it away: the tables
  that need a look and the checks a dish can move to take seven tenths of the height at the most. Three
  tables that need a look are all in sight on a phone held sideways, where it was two of them.

`apps/pos_app/test/sheet_fits_test.dart` opens the four on a phone of 844 by 390 and on the smallest one held
sideways (568 by 320), and reads that every sheet in `lib/` says both words of the first rule.

## Typing on a phone held sideways

An iPhone held sideways is 390 high and its keyboard takes 209 of that, so 181 are left. Until 2026-12-27
nothing there was made for that. On a check the bar takes 56, and the allergies, the seats and the courses
took the rest: the box a dish is looked for in lay under the keyboard, and so did every dish it found. A
box over the screen kept 180 for itself (what it keeps clear of the screen, its title, its padding, its
buttons), and nothing was left of the line that is typed in: a guest's number, a PIN, a note to the kitchen,
the cash taken and who is tax exempt were typed without being seen.

- **What is typed on a check has the room** (`RoomToType`, `lib/screens/room_to_type.dart`). While a dish is
  looked for on such a phone the ticket, the line of checks, the seats and the courses step aside, and the
  box and what it finds have the whole width. They are back as they were once the keyboard has gone: a dish
  that is tapped takes the keyboard away. It is so on a phone held sideways with its keyboard up and nowhere
  else.
- **A box takes next to nothing for itself there** (`lib/screens/compact.dart`). It stands 6 from the screen's
  top and from the keyboard (`boxInset`, and `SlimBoxes` for a box that says no inset), and its title is one
  slim line. What a box keeps around its title and around what it holds no theme can say for it, so **a box
  that is typed in says `titlePadding: boxTitle(context)` and `contentPadding: boxInside(context)`**, with
  the padding it has everywhere else as the second word where that is its own. The line has 80 then, and the
  buttons are in sight under it. Upright, on a tablet and on a Mac each box is as it was.
- **A box with a list under its line scrolls as a whole there** (`scrollable: onItsSide(context)`): the dish
  finder, the menu editor's pick from every dish, the ticket a print layout is looked at with. A box that
  holds a grid of choices (`ChoiceGrid`) cannot say so: the toolkit has no way to measure one.
- **The keys of a PIN box stand beside its line** (`PinPrompt`), 44 high, all twelve in sight. Upright they
  are under the line as before. It is the same box when the phone is turned, with what was typed in it.
- **Every reason is in sight with the buttons**: why a dish comes off, why a check was not paid. Those boxes
  are wider there, so four reasons stand in one row, and a choice's tile is as low as a finger allows
  (`ChoiceTile.least`).
- **What an empty place says scrolls** where it has less room than its words need (`MiddleWords`). It spilled
  over the edge.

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

Two more had less until 2026-12-25, each for the room it stood in:

- **The pencil on a bag's heading** (`_CourseHeader` in `lib/screens/order/ticket_lines.dart`) took a finger
  on 40 by 32, as tall as the heading. It is 44 across now and still as tall as the heading, 32 between its
  two lines: **the heading stays slim**. A pencil of 44 by 44 was built and taken back the same day: it
  made every bag's heading on a to-go check 12 taller, on the screen where a phone has the least room to
  give, for a button that is pressed once for a bag. Space on a phone is dear (the owner's rule), so this
  one button keeps less than a finger's height on purpose. Every bag's heading is as tall as another, with
  its pencil or without ("Any bag", a closed order, a dish in hand).
- **The cross on what was picked for a text** (`_Off` in `lib/screens/texts/attached.dart`) took a finger on
  28 by 28. A picked picture is 64 across and opens when tapped, so a cross of 44 by 44 inside it would
  have taken the picture's middle. The cross is drawn where it was, and what takes the finger is a square
  of 44 that stands over the picture's corner, over the 8 the strip keeps above it and over 20 kept after
  it: a picture stands 20 from the next thing (it was 8), the strip is as tall as it was (72), and the
  picture's middle is 8 clear of the cross's room. A file's cross has the file's own corner to stand on,
  and the file's name has the width it had. **A thing in that strip keeps the room over it and after it
  itself** (the list has no padding above and no gap between): room that belongs to nobody takes no finger.

Two are still smaller: the arrow that folds a strip, and the pencil above in its height.

A button that is only a sign has a name (`tooltip:`, or `semanticLabel:` on the sign where the screen has no
room for a tooltip to show: the phone strip, the sign-in pad, a kitchen screen). A screen reader says it and
a long press shows it. A minus is "One fewer" and a plus "One more" ("One guest fewer", "One guest more"
where guests are counted).

## A list that is picked from

A list that is picked from (a dropdown) is as wide as its longest name unless it is told otherwise, and
then a long name runs out of the box the list stands in. Three in the settings did until 2026-12-25, and
each is told the same way as the one in a discount ("Above a phone's keyboard"): `isExpanded: true`, and
every name in it one line cut with dots (`overflow: TextOverflow.ellipsis`).

- **Print whole at** (Printers, To-go orders): as wide as its box, with its arrow at the box's end, as the
  list of printers on the same page. A station of a long name was drawn over the box's edge.
- **Add a station** (a printer's card): it stands in a row of chips that wraps, where "as wide as the box"
  would put it on a line of its own. It is as wide as its longest name where that fits and no wider than
  the card (`IntrinsicWidth` around a list that says `isExpanded: true`). It was as wide as its longest
  name whatever the card, and a station that prints nothing yet has 25 letters after its name.
- **Sign out when the camera has not seen the person for** (Location settings, hands-free): the list
  stood at the row's end, and on a small phone with large type it left the words beside it a few letters
  across, broken in the middle of a word. Where the card is narrower than 340 (times the type's scale)
  the list goes under the words, as wide as they are; on a phone of 390 across it stands beside them as
  before. Reflow, not zoom.

## A top bar on a phone

A phone's top bar keeps signs, not words (`compact` in `lib/screens/compact.dart`): a word costs the title
the line under it that says the hub is away (`BarTitle`). **Runs** on the Deliveries screen kept its word,
and on a small phone with large type "The hub is not answering" was cut short beside it. Under 600 across
it is a sign with that name (a long press shows it, a screen reader says it); from 600 it is the word.

## What holds as it is

The audit of 2026-12-24 named four boxes of a fixed height around words. On a phone of 320 by 568 with type
at 1.3 each holds, in a test and in a picture drawn with a device's letters, so none was changed:

- the strip of days over the reservation book (48 high): a chip is 35 high in the 36 the strip leaves it;
- the bar of rooms over the floor (54 high): a chip is 37 high in the 38 the bar leaves it;
- the square around how many a party is, on the waitlist and in the book (40 by 40): "12" is 24 across
  in it and "100" is 36, each on one line 31 high.

Measured with a device's letters at 1.5 as well: both chips keep their words whole (the frame stops at 36
and 37 and gives up its own padding), and "12" still fits its square; a party of 100 does not (its figure
is 40 across and goes to a second line). A square that grows with its figure belongs with the next change
to those rows.

## What is tested

`apps/pos_app/test/small_phone_test.dart`: on a phone of 320 by 568 with type at 1.3 and on one of 390 by
844, in the app's own look. The pencil on a bag's heading is 44 across and as tall as its heading (32 with type
of the usual size), takes a finger in each corner, a finger beside it picks the bag, and every bag's heading
is as tall, with a pencil or without, on a closed order too. The cross on a picked picture and on a picked file is 44 by 44 and takes a finger in each
corner; the picture is as large as it was and where it was, its middle opens it and takes nothing off, the
cross's room ends before the next picture, and a file's name has the width it had. The three lists keep
inside their boxes with stations of long names, a name in them is one line, the list of stations is no
wider than its names where they fit, and the hands-free list is under its words on a small phone and
beside them on a phone. Runs is a sign with its name under 600 across and a word from there. And the four
boxes that hold: the chips of the days and of the rooms are whole in their strips, and a party's size is
one line in its square. The buttons of a box that asks why, or which, are the menu's own tiles with the usual
type and hold two lines of a name with large type.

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


`apps/pos_app/test/typed_on_its_side_test.dart`: on a phone of 844 by 390 and on the lowest there is, 812 by
375, with 216 of keyboard. A dish is typed and found over the keyboard, and the check is back once it has
gone; a to-go order's name and number are typed in sight, on an order with dishes too; a guest's number, the
cash taken and how else it was paid are typed in sight with their buttons, and a discount's amount in sight;
every key of a PIN box and every reason of the two boxes that ask why is in sight; the PIN box keeps what was
typed when the phone is turned. A box leaves the check and the map of tables behind it as they stand, on that
phone, on an upright one and on a tablet (`nothing-shifts.md`). A line at the foot of a box is in sight where
the phone tells of its keyboard in one step, and one that was scrolled away by hand stays away; what an empty
list says scrolls in too little room. A scan reads that every `AlertDialog` that holds a line to type in says
both paddings, or scrolls as a whole. `menu_tabs_test.dart` holds that the box a dish is looked for in takes
no tap from the moment a category opens: a phone's keyboard came up for a box on its way out.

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

`apps/pos_app/test/look_leftovers_test.dart` ("The board of what is sold out") measures a dish of eighty
letters on the board in the letters a device draws: the button under the name at the row's end on a phone
of 320 in both sizes of type and on one of 360 in large type, no word broken, beside the name on a phone of
360 and of 390, and the row on a phone of 390 as tall and its name as wide as before the change.

Two older tests of the menu (`compact_layout_test.dart`) fold the categories on a screen 420 high where
they used a screen 560 high: with shorter tiles a screen of 560 has room for all of them over two rows of
dishes, so nothing folded there any more.
