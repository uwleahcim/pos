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
  line, at the row's end. That is a phone of 320 across with large type; any other keeps the button beside
  the name (the box has had the phone's width since 2026-12-27, `one-look.md`). Before, a dish of eighty
  letters had 70 across on the smallest phone with large type, and "Aromatic" went on as "Aromati" and "c".
- **So does a row of a page that says something and ends in a button of words**: a screen that is not enrolled with
  its **Enroll**, a screen's key with **Take back**, a party that left with **Put back**. It is a `RowWithButton`
  (`lib/screens/row_with_button.dart`). Where the button would leave the words less than 128 (more with larger type,
  as much as the type is larger) it stands under them, at the row's end. Flutter's own row gives the words whatever
  the button leaves: until 2026-12-29 "This screen is not enrolled" and what it means took 21 lines beside its button
  on the smallest phone with large type, one or two words to a line.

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
where a dish's is as tall as its width asks (1.55 times as wide as tall; next section).

- **As wide as a dish's tile, on every screen.** The grid has as many tiles across as before, on a phone,
  an iPad and a Mac, so a category stands where it stood. Only its height changed.
- **The dish tiles keep their size**, and so do the tiles of a dish's sizes and choices under them in the
  menu's own grid. (In a box or a sheet, where a grid holds choices alone, they are short: next section.)
- **A grid that holds dishes as well keeps a dish's height for every tile**: a menu of one category, which
  shows that category's dishes at the top (`docs/menus.md`), and a category that holds categories and
  dishes of its own. Tiles of two heights never stand in one grid.
- **A category that holds only categories** shows them short as well, and they are the same tiles when one
  of them is opened and they go to the top.
- **With larger type the tile is taller** by as much as the type is larger, and lower than a dish's still.
- **A name takes two lines**, with the count of dishes under it, or three where the tile has room for them. It is drawn
  smaller before a word of it is broken ("Combinatio", "n Plates") or the tile is too low for its lines (`FewLines`,
  "Words are whole"). The frame of an open category is wider and is drawn over the tile, so it takes none of the words'
  room: until 2027-01-01 "Sushi & Sashimi Entrees" was whole on a phone of 412 and cut as soon as it was opened.
- **An open category keeps its tile's size**, with the way back on it, and the categories fold away only
  as far as the dishes under them need. With shorter tiles they fold less: on a phone ten of them stay in
  view over an open category where six did.

## A dish's tile

Every dish of an evening is rung in with its tile, so both of its names are whole on it, on every screen. Until
2027-01-01 a tile was as tall as its width asks and no more, and a name had two lines. On the smallest phone 19 of the
restaurant's own 539 dishes were cut ("Bean Curd with Assorted Vegetab…"), and with large type 239. On a phone of 411 or
more three tiles stand side by side, 124 across and 80 high, which is too low for two lines and the other name.

- **It is never lower than its words need**: 92 (18 around them, 74 for them), more with larger type, as much as the
  type is larger. A tile 143 across or wider is that tall by its width, so on a phone of 390, on an iPad on its side and
  on a Mac it is as tall as it was. Who reads the menu in Chinese gets 6 more where the tile is as low as that: one
  line of Chinese, and up to three of the small English under it.
- **A name goes on in a second line, then in a third, and is drawn smaller last** (`_DishNames` in
  `lib/screens/menu/tiles.dart`): as large as it stands whole, down to seven tenths. On a phone of 390 no dish of the
  restaurant is smaller than any other, on one of 412 one in thirteen is.
- **The other name has a line at the least**, and more where the tile has room for them.
- **The sign of a dish that asks for something stands in the corner** and takes no line of its own, as it did: the
  other name ends before it.
- **Its number, how many of it are on the check and its price are whole beside each other** (`_EndToEnd`): where the
  tile is too narrow for the three, all of them are drawn smaller by the same. With a dozen of a dish on the check the
  number beside them was cut: of "W010" a phone with large type showed the W.
- **The names stay where they are** as the dish is rung in, runs low or runs out: what stands at the tile's top is as
  tall in each case.

## A choice's tile is short in a box

A dish's options, why a dish comes off the check, why it is comped, why a check was not paid, what goes in the bag
and what a delivery costs are asked with the same tile, in a box or a sheet (`ChoiceGrid`). There a grid holds choices alone, so
its tiles are as tall as their words and no more (since 2026-12-27): 78 high, for what heads the tile, its
price and a name of two lines. As tall as a dish's, 100 to 116 on a phone, more than half of each was empty:
a delivery showed two of its five choices whole before scrolling, and now shows all of them.

- **With larger type the tile is taller**, by as much as the type is larger.
- **And fewer stand side by side** where a tile would lose the room for its words (`ChoiceGrid.across`): on a
  small phone with large type each has the box's whole width. Two across, "Guest changed their mind" and "Up
  to 20% or $20" were cut there.
- **Nothing moves with a tap.** A tile that is picked gets a line over its name or a minus in its corner; both
  have their room from the start, so the grid is as tall after the tap as before. Its wider frame is drawn over
  the tile, and its words stay where they are.
- **What heads a choice of a dish inside a dish** is that dish with the question, "Kappa Maki · Sauce on the side", and
  where the tile has no room for both the dish alone: the choices say themselves what they are.

## A dish on the check

The check is the list that is read most, and on a phone and an upright tablet it is the narrowest. A line of it
(`_lineTile` in `lib/screens/order/ticket_panel.dart`, its parts in `ticket_lines.dart`) is as tall as its words,
and what is around them stands close (since 2026-12-27):

- **A line of one name is 48 high**, which is what a finger needs, and 40 on a Mac, where a pointer points. One
  with a line under it, a choice or a note, is 50 (it was 64), and every line more adds its own 16.
- **The name has the room that edges and gaps took**: 218 across on a phone of 390 (it was 164) and 138 on an
  upright iPad (86). A dish of 62 letters takes five lines there where it took eight, and no word of it is broken
  on a phone of 320 with large type.
- **The count, the price and the bin stand by the name's first line**, however many lines come under it. The
  box of the count begins under the first letter of the course's heading.
- **A dish that was taken off keeps the room of its bin**, so its name does not break anew when it is voided and
  its price stays under the others. On a check that is closed no line has a bin, and the prices stand over the
  amounts of the totals.
- **A sum is never cut.** The price's column is 64 across (more with larger type), which holds "1,200.00"; a
  longer one is drawn smaller in it.
- **In a stack in hand** (`CheckList.cover`) each card shows its count and its name whole; 15 of them were under
  the card in front.

## Under the dishes of a check

Under its dishes a check says what it comes to: what came off it and what went on, the tax, the total with **Split**,
**Labels** and **Bill**, what was paid, and what is due. A table with a comp, a discount and the gratuity that pays no
tax and has paid twice has ten such lines. Until 2026-12-28 they stood under the list on every screen, however many
there were. On a phone on its side the dishes kept 85 of the 334 there are, and 27 with large type; on a small one the
total, its buttons and what is due stood under the edge of the screen, where no finger reaches them.

- **The dishes keep 150**, which is three of them (`_DishesAndFoot` in `lib/screens/order/ticket_foot.dart`). Where all
  of it would leave them less, what came off, what went on, the tax and what was paid stand AT THE END OF THE DISHES and
  scroll with them, in the colour they have under the list. That is a phone on its side, a small phone with large type,
  and a check that many paid a part of.
- **The total, its buttons and what is due stay in view** on every screen, whatever else there is.
- **It is known before anything is placed.** Each of the lines says how tall it will be (`_FootRow.tall`): a new kind
  of line there says it too. A keyboard that rises asks once and not at each of its frames.
- **A line that has too little room goes on in a second one**, and in a third where it must, with its sum beside the
  first. What came off says less before it does that: without who approved it, and then its name alone.
- **The list with something at its end** (`CheckList.end`) keeps it at the foot of its room under a short check, and it
  stays where it is while a dish is in hand.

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

**A question scrolls too**, though nothing is typed in it: it says `scrollable: true`. A phone on its side leaves a
box about 190 for its words, and a question of four lines with a long name in it has more on the smallest phone in
large type. A plain `Text` in a box that does not scroll is cut at the box's foot there, between two lines, and
nothing on the screen or in Flutter's own reports says that there was more. Until 28 December 2026 twenty-five
questions could not scroll. Where the first thing in what scrolls is a field, it stands 8 under the title: its label
is half above its edge, and is cut through the middle otherwise.

**A picture gives way, words do not.** The box a face is enrolled in stood 280 by 210 for the camera whatever the
screen had, and ran over its foot on a small phone in large type, the count of the views under the stripes. Its words
have the room that they need now, the camera has what is left, and the box scrolls only where less than 96 would be
left for it.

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
  top and from the keyboard (`SlimBoxes`, which stands around the whole app: no box says that itself), and its
  title is one slim line. What a box keeps around its title and around what it holds no theme can say for it, so **a box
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

The price of a dish on the check is held to comp the dish, and its words are 20 high. A finger anywhere in its
column takes it, from the top of the line as far down as the box of the count reaches (`_PriceReach` in
`ticket_lines.dart`): 64 by 48 where it was 60 by 20, and the line is no taller for it. The bin at the line's end
is 44 across and as tall, and the count's box 54 by 48 with its margin.

**The answers of a small question** ("Ask for which options?", "Which screen gets the test?") are rows of 44, a
`PickRow` (`lib/screens/pick_row.dart`). Flutter's own are 36 high, one right under the other: a finger between two of
them took either, and what it took was the answer (until 2026-12-29).

**The whole box of a list that is picked from takes a finger**, not its words alone. In the boxes of a desk phone
(Location settings) only the 24 of the words did, though the box is 48 high: it is a `DropdownButtonFormField`, whose
box is its button, and not an `InputDecorator` around a list. The printer whose prints the log shows was picked on 24
as well: a list on its own keeps the 48 that it has without `isDense: true`.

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
  name whatever the card, and a station that prints nothing yet has 25 letters after its name. It is 48 high, as
  the chips beside it are for a finger; `isDense: true` made it 24, right over the next line of the card.
- **Sign out when the camera has not seen the person for** (Location settings, hands-free): the list
  stood at the row's end, and on a small phone with large type it left the words beside it a few letters
  across, broken in the middle of a word. Where the card is narrower than 440 (times the type's scale)
  the list goes under the words, as wide as they are: on every phone, since on one of 390 across the words
  took ten short lines beside it (until 2026-12-29 it stood there still). Reflow, not zoom.
- **A desk phone and the screen it is linked to** (Location settings): the two lists stand beside each other where
  every name that can be picked is whole there, and else the screen stands under the extension, for all phones alike.
  What is counted is the screens the hub knows and each extension as if its phone were offline: a phone that goes
  offline moves nothing, and neither does a name that is being typed. Closed, a list says "t1" where "t1 (this device)"
  has no room; open, it says which screen that is. Until 2026-12-29 a phone read "201 (offli…" and "t1 (this d…".

Every name in every such list says `overflow: TextOverflow.ellipsis`, a short one too. A name that does not goes on in
a second line, and in the closed box that line is hidden with nothing to say so: until 2026-12-29 the box of a new dish
read "Dinner › Chef's" on a small phone, as if that were the name of the section.

## Help is never cut

The line of help under a field ("In that account's GloriaFood admin: Others, Third party integrations, the key
of the integration…") is read to its end, on the narrowest box in the largest type. By itself a field gives it
one line and three dots, so thirty fields each said how many lines theirs may take, and on a phone three of
them still ended in the middle of what to do. It is said once now, in the theme (`helperMaxLines` in
`lib/screens/theme.dart`), and a field says nothing. What is wrong with what was typed stands in the same place and
is whole too (`errorMaxLines`): where it is the help again, in the colour of a mistake, it takes the same room.

The words inside a search box have one line and no more, so they are short: "Name, number or word" over the
texts, "Table, order, guest or dish" over the tickets a layout is drawn from. What a row under **Add to paper**
is for is read to its end too.

## Words are whole

On a phone whose type is set large, the common phone of somebody over forty, no word on a screen ends in "…", none
is broken in the middle, and no number is half hidden. Until 2026-12-28 fifteen minutes read "5 min" in Quote times on
such a phone, and 120 showed no more than its "20" on every screen, an iPad too; the sum on a phone's **Check** tab was
"$1…", who was calling was "781 555 0…", and a year's sales over a million went on in the next line of the report in
the middle of the number.

What has too little room for its words does one of these, by what it is:

- **What a page is called, in its bar**, is drawn smaller, down to seven tenths of its size. Where that is too little
  it is said shorter ("Menu" for **Menu editor**), and only then is it cut. That is a `OneLine`
  (`lib/screens/one_line.dart`), never a plain `Text`: a `Text` in a bar is cut as soon as the buttons beside it
  leave it too little.
- **What a small tile is called** (a category, a choice of a dish, a reason to void) has two lines, or three, and they
  are drawn smaller before a word is broken or the tile's foot cuts the last: a `FewLines`, in the same file.
- **A sentence that can be said shorter is.** Its forms stand in the code, the longest first, and the first that has
  room is said (`firstThatFits`).
- **A name on a row** (a guest, a dish, a printer) goes on in a second line.
- **What is read in one go stays on one line** where a sentence goes on in the next: a phone number (`together`), the end
  of a tag, "…4f2a" (`endingIn`). **What is longer than any line** (an address on the network, a certificate's
  fingerprint) goes on after a dot or a colon and not in the middle of a part (`inParts`). All three are in
  `lib/words.dart`.
- **A name on a chip** (a printer's station) is drawn smaller where the chip is as wide as its box and still too
  narrow: an `OnAChip`, in the same file as `OneLine`. By itself a chip lets the end of its words fade out, with no
  dots to say that something is missing.
- **A small box for a number** is as wide as the longest number it is made for, at the size of type the device is set
  to (`numberWide`, `lib/screens/number_room.dart`). A number too wide for its box is not cut with dots, as words are:
  the box shows the end of it, and nobody can tell.
- **The label of a box** is never cut by the box: the box is as wide as its label (`labelWide`), or the label stands
  on the box's edge from the start. The two names a dish has for the kitchen do that: in an empty box both read "On the
  kitchen ticket, …" on a small phone with large type.
- **The sums at the end of a report's rows** stand under each other in a column as wide as the widest of them
  (`columnWide`), and so does how many of each dish there are, where a check is split: "25×" is one line in any type.
- **What a part of a report is called** stands beside the sum it came to while that leaves it two lines with no word
  broken; where it would not, the sum goes under it, at the end (`ReportHeading`, `reports-look.md`).
- **Buttons side by side** leave out their icons first, and then stand on two lines.

Nothing else moves for it: a line whose words are drawn smaller is as tall as it was. How wide words are is asked in
`lib/screens/words_room.dart` and nowhere else, at the size of type the device is set to.

What may be cut stands in a table with its reason (`mayBeCut` in `test/words_whole_test.dart`): the longest names there
are, a dish of eighty letters, and the beginning of something that stands whole elsewhere. What is whole by now has to
leave the table. On the smallest phone (320 wide) with large type as well, a few hints in empty boxes still end in "…"
("Phone (if they give one)").

## A top bar on a phone

A phone's top bar keeps signs, not words (`compact` in `lib/screens/compact.dart`): a word costs the title
the line under it that says the hub is away (`BarTitle`). **Runs** on the Deliveries screen kept its word,
and on a small phone with large type "The hub is not answering" was cut short beside it. Under 600 across
it is a sign with that name (a long press shows it, a screen reader says it); from 600 it is the word.

What that line says has shorter words for a narrow bar (`brieferOf` in `lib/screens/bar_note.dart`): "The hub is not
answering: this may be behind", "The hub is not answering", "No hub answers", "No hub". The first that stands whole is
said. Each trouble has such a row, and the last of it is eight letters long at the most, which is what the arrow back
and four buttons leave on the smallest phone with large type: "Not read", "Sign in", "Old hub". Until 2026-12-28 the
line ended in dots there on 26 screens ("The hu…", "Something went wr…").

The name of a page a tap opened stands right beside the arrow back on a phone, 56 from the edge, and may go on to
the first button (`PosPageRoute` in `lib/screens/theme.dart` says so for every page). A bar by itself leaves 16 more
on both sides: with four buttons that left "M…" of **Menu** on a phone of 320 with the usual type, and "Floo…" of
**Floor plan**. A long name with no button beside it keeps 16 off the edge itself (**Food cost for each category**).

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

`apps/pos_app/test/check_foot_test.dart`: a check with every line there can be under its dishes, on ten screens from a
phone of 320 across to a tablet, four of them phones on their side. The total, its buttons, what is due and the dishes
are in view on each; what has no room is reached at the end of the dishes, whole, and is tapped there as it was under
them; it changes its place at 150 and not a point sooner or later, for a table and for an order to go. The scene stands
in `every_look.dart` too, so every other sweep over all screens draws it.

`apps/pos_app/test/small_phone_test.dart`: on a phone of 320 by 568 with type at 1.3 and on one of 390 by
844, in the app's own look. The pencil on a bag's heading is 44 across and as tall as its heading (32 with type
of the usual size), takes a finger in each corner, a finger beside it picks the bag, and every bag's heading
is as tall, with a pencil or without, on a closed order too. The cross on a picked picture and on a picked file is 44 by 44 and takes a finger in each
corner; the picture is as large as it was and where it was, its middle opens it and takes nothing off, the
cross's room ends before the next picture, and a file's name has the width it had. The three lists keep
inside their boxes with stations of long names, a name in them is one line, the list of stations is no
wider than its names where they fit, and the hands-free list is under its words on a phone and beside them on
a tablet. Runs is a sign with its name under 600 across and a word from there. And the four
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
`IconButton` has a name. That a question scrolls as well is held where every box is opened
(`every_box_test.dart`: none with words in it that nothing in it can scroll).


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

`apps/pos_app/test/dish_tile_test.dart` reads both names of the restaurant's longest dishes on their tiles, in the
letters a device draws, on six phones, English first and Chinese first; how tall the tile is on each, where its sign
stands, and that the names, the number and the price stay where they are once the dish is on the check. It holds a
category of three words whole open and shut, 4 between what heads a choice and its price, a choice's words in their
place as it is picked, and its name level with the one beside it, whether it has a price or not.

`apps/pos_app/test/check_line_test.dart` measures a dish on the check in the letters a device draws: the room its
name has on a phone, a small phone with large type, an upright and a lying tablet and a Mac, with no word broken;
a line's height with one line of words and with two, for a finger and for a pointer; the count, the price and the
bin by the first line of a name of many lines; a sum of 1,200.00 and one of 12,000.00 whole in the column; a finger
in each corner of the price's column that opens the menu to comp; a dish that was voided and a check that is closed.

`apps/pos_app/test/look_leftovers_test.dart` ("The board of what is sold out") measures a dish of eighty
letters on the board in the letters a device draws: the button under the name at the row's end on a phone
of 320 in large type, beside the name on the same phone in type of the usual size and on one of 390 in both,
no word broken, and how tall the row and how wide the name is on a phone of 390. "The card of a printer" holds that
its words end as far from the card's right side as its title begins from the left one, that "first" stands apart from
the title, and that a finger has 44 at least to pick a station by.

`apps/pos_app/test/words_whole_test.dart` measures every word of every screen and box (the two lists of `one-look.md`,
"Every screen is drawn in every look and size") on a phone with large type and on the smallest phone, in the letters a
device draws, and every report a second time with a million more on each sum; and the questions (the third list there)
on the smallest phone with large type, upright and on its side. The pages of all prices and of all costs and a dish's
own page are measured on a tablet with large type too. On that phone it takes the hub away under every
screen, lets it fail, and ends the hour of the PIN, and what the bar says of it is whole too. A word is whole where it
ends in no dots, is not broken, and does not stand under the edge of its place. Each is drawn over another page, as it
stands in the app: its bar has the arrow back. A list builds only the rows that show, so every screen is drawn twice
more in a window as tall as seven phones: that is where the words further down a page are read. On the smallest phone
with large type words may end in dots there, but none is broken and none is hidden. It holds the names
beside four buttons on the smallest phone with large type, that no name ends at the edge of the screen, the boxes of
three digits, the sum on the **Check** tab and the bar of a call on five screens, a line and a tile that are drawn
smaller before they are cut, and the scan for a page called by a plain `Text`.

`apps/pos_app/test/whole_words_test.dart` holds that no field says how many lines its help may take, that a
long help is whole on a phone of 320 in large type, the words named above in the letters a device draws, on
a phone, a tablet and a Mac, that no word of a category's name is broken on its tile, and that every name in every list
that is picked from ends in dots where it is cut.

`apps/pos_app/test/finger_test.dart` measures the answers of the small questions and the printer that is picked in the
print log, and holds that such an answer is a `PickRow` everywhere; `desk_phone_test.dart` taps the box of a desk phone
where its words are not. `apps/pos_app/test/row_with_button_test.dart` measures the words beside a button and over it on
six screens, holds that a row whose button has room looks as Flutter's own does, and that no `ListTile` ends in a button
of words.

Two older tests of the menu (`compact_layout_test.dart`) fold the categories on a screen 420 high where
they used a screen 560 high: with shorter tiles a screen of 560 has room for all of them over two rows of
dishes, so nothing folded there any more.
