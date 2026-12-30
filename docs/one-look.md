# One job, one look

The owner, 2026-12-01: "Keep the interface language the same through out the whole pos." And of a window
that had tick boxes where the app already had buttons for the same job: "No need for check marks."

A thing the app does in many places is done with one widget, so it looks the same and answers a finger the
same wherever it is met. A second look for the same job reads as a second thing, and somebody at a screen
then has to learn it twice. This page lists the jobs that have one look, and the test that holds each.

## A screen comes in one way

Every screen the app pushes is pushed with `PosPageRoute` (`lib/screens/theme.dart`): it comes out of what
was touched to open it (a row, a table, a button) and goes back into it, in about a third of a second and
faster on the way back (`motion.md`). A screen nothing was touched for rises a little and fades in. A
screen opened from a report arrives as one opened from the home screen does: no screen asks for its own
way. On a device set to reduce motion the screen is there at once and nothing moves.

- No `MaterialPageRoute` in `lib/`: the test fails on the first one.
- On an iPad or an iPhone a screen is left with its back arrow. A swipe from the edge goes back on no
  screen of the app, where before it did on the fifteen that were pushed with the plain route.

## A screen that is reading shows one mark

A screen or a pane that has nothing to show yet shows `ExpressiveLoadingIndicator`
(`lib/screens/expressive.dart`), in the middle of where its content will be.

- **The small ring stays for the small wait**: inside a button that is busy, or at the end of a row that
  is sending. That is another job (this one thing is working, the rest of the screen is there).
- **Over black the ring stays too**: the camera's picture before it is up, and a video before it plays.
- The test: only `lib/camera.dart` and `lib/screens/text_video.dart` centre a ring.

## A PIN is tapped on keys of one make

`PadKey` (`lib/screens/pad_key.dart`) is a key of a PIN pad. The sign-in's pad and the pad in every box
that asks for a PIN (`PinPrompt`: a manager's approval, the back office, the time clock) are made of it.

- **A digit** is a filled pill. **C** and **the erase key** are outlined ones, C in the red of taking
  everything back.
- **The erase key is drawn** (an icon, named "Erase" for a screen reader). Typed as the character it came
  from whatever font the device had one in.
- **A key under a finger** gives a little and squares its corners.
- **A key is as big as the room its pad gives it**, and what is written on it goes by its height. The
  sign-in's keys are 62 high. The box's are half that, because a keyboard has to fit over the box on a
  phone. It is the same key at two sizes, and the pad says the size, not the key. On a phone held sideways
  the box's pad stands beside the line, and its keys are 44 high (`how-much-fits.md`, "Typing on a phone held
  sideways").
- **While a PIN is being sent no key takes a tap**, on either pad.
- **In a box the pad takes no keyboard focus**: the box keeps the keyboard while keys are tapped, and Tab
  goes from the box to Cancel.

What stays different, and why: the sign-in shows the PIN as four dots and has no box to type in; a box
that asks for a PIN has a box, because a keyboard and a badge reader type into it (`docs/location-settings.md`, "Auto-confirm PINs"). Making
those one would change how a PIN is taken, not how it looks.

## A picked button is lit, with no tick

A button that is on is highlighted as the theme has it (`chipTheme` in `lib/screens/theme.dart`): no tick,
no icon, no colour of its own. A lit button is as wide as a plain one, so nothing beside it moves when it
is tapped (`docs/nothing-shifts.md`).

- Nothing in `lib/` passes `showCheckmark: true` or a `checkmarkColor`: the test fails on the first.
- The three that did until 2026-12-04: who holds a power (`docs/roles.md`), **Every year** on a date that
  earns more points (`docs/points.md`), and **On the tickets at** in the menu editor (`docs/modifiers.md`).
- A pair of the toolkit's joined buttons (`SegmentedButton`) ticks the picked one unless it is told not
  to. Every one in `lib/` passes `showSelectedIcon: false`: the test counts them file by file. The last
  that did not, Edit and Preview in the print layout editor on a phone, are now the app's own buttons for
  one of several (`ExpressiveButtonGroup`, `docs/print-layouts-look.md`).
- A test of a look runs in `PosTheme.light()` or `PosTheme.dark()`: the toolkit's bare theme ticks a
  picked button, and would show another app than the devices do.

**A tick says done, never picked.** Until 2026-12-24 eleven more places ticked what was picked. Each is
now lit, and nothing else says it:

- The server of a table, in **Seat** and **Change server** (`server_picker.dart`). The tick also made the
  picked button wider than the others, so the names beside it moved at a tap.
- Who pays a check, in the menu under a seated guest's name: one line that says what a tap does, "Omar
  does not pay" or "Omar pays" (`guest-list.md`). The **Pays** mark beside the name says how it stands.
- A dish in hand on the split screen: its row is lit, and no ring stands before a dish, so a dish starts
  under its check's name. The way in force there (By seat, Evenly, One check) is lit and keeps its own
  picture.
- The fee picked in the list of delivery fees (`delivery.md`).
- The guest who paid, on **Who paid?**: the filled button of the theme beside outlined ones, no mark
  before a name.
- The colour picked in **Display & theme**: its shape, its ring and its bold name say it.
- The ticket picked in **Preview with existing ticket** of the print layouts.
- A bag that is leaving, on **Deliveries**: the card is lit and edged. No ring and no clock stand before
  a bag; "not sent yet" is said in words beside its name, as before.
- **Pay at pickup** in **Quote times**: a switch where a tick box was.
- The thumb of every switch: `switchTheme` has no `thumbIcon`, so on is the thumb's side and colour.

What holds it:

- Nothing in `lib/` builds a tick box (`Checkbox`, `CheckboxListTile`) or a ticked line of a menu
  (`CheckedPopupMenuItem`): on or off is a switch, one of several is a lit button. The test fails on the
  first.
- The ticks that stay say that something is done or right: a dish a cook made, a paper that printed, a
  key that works, a check that is paid, a shift that is closed, **Close** on a check. The test holds the
  list of every file of `lib/` that draws a tick and how many it draws: a new one is added to that list
  on purpose, with a look at whether it says done.
- A fee that is picked and a bag that is leaving also say so to a screen reader (`selected`). The other
  places do not yet, and did not with their tick either.

Not done: the ring before each line of a list where one of several is chosen (filled for the one chosen,
empty for the others) in the box for cent rounding, the stations of the menu editor and the organizer of
the print layouts. A ring is not a tick, and whether those lists lose it is a question for the owner.

## What opens under its line has one arrow

A row that opens in place has the arrow `FoldArrow` (`lib/screens/fold_away.dart`): down while what it
opens is away, turned up while that is out. What it opens comes out from under the line with `Unfold`
(`motion.md`).

- No `Icons.expand_less` in `lib/` but on the tile of an open category of the menu: the test fails on
  another. The print layout editor had its own until 2026-12-04; its rows now have this arrow
  (`docs/print-layouts-look.md`).
- The slim line of a to-go order on a phone drew an arrow of its own until 2026-12-25, while the same
  details had this arrow beside their boxes. Both are `FoldArrow` now (`to_go_details_look_test.dart`).

## A row of a list is one card

A check in the list of checks, a party on the waitlist and a booked table are rows of one make, `RowCard`
(`lib/screens/row_card.dart`): a badge, a name, a line under it, and the row's next step or an arrow at its
end. How tall it is, how far from the next, and where two stand side by side: `docs/how-much-fits.md`.

## A moment for what was done has one mark

Where the app says that something was just done, or who is speaking, it says it with one of the Expressive
shapes with a sign on it: `ShapeBadge` (`lib/screens/moment.dart`), drawn with the shapes of
`expressive.dart`. Where it says something has just happened it springs in once, in under half a second;
on a device set to reduce motion it is simply there.

- **Paid in full** on the guest display: a tick, on the green of what is paid.
- **A tip added** there: a heart.
- **The restaurant** over its welcome: the first letters of its name ("CS"), and a heart over the thank
  you after a paid order.
- **The two lists of the pickup board**: a mark beside each title.
- **Everything made** on a kitchen screen with no ticket waiting: a double tick, on the green of what is
  made. It springs in only when a tap at that screen finished the last ticket.
- **What a ticket is**, at its head on a kitchen screen: a table, a bag, a glass, each on a shape of its
  own (`kitchen-screens.md`).
- **A menu just saved**, on the Save button of the menu editor: a tick, on the green of what is done,
  until the next change is typed (`menu-editor-look.md`).

It is not a second loading mark (`ExpressiveLoadingIndicator` is that) and not a button: nothing on it is
tapped. A new "done" (a ticket sent out, a layout saved) takes this mark, not an icon in a circle of its
own. `moment_test.dart` holds it.

## How much of the most is a tint on the row

Where a list of counts says how each compares with the largest (All day on a kitchen screen), the row
itself is tinted from its front by that share: `MeterFill` (`lib/screens/grow_in.dart`). It takes no room,
so the list is as tall as one without it, and it is not a second bar under the words. Under a `GrowIn` the
tints grow in once as the list opens (`motion.md`, "A length grows in once"). A new list of counts takes
this, not a bar of its own make.

A contest's board is such a list: each row is tinted as far as its figure (the count, or the money in a
contest on sales) is of the first place's, so how far apart the places are is seen before a number is
read. A board that is over is tinted in grey. How much **of all** is said the same way: under a note for
the shift the words "Seen by 2 of 4" stand on a band that is tinted as far as the staff have seen the note
(`seenShare`, `lib/shift_notes.dart`). The words say it; the tint only repeats them.

## A report is a page of cards

Every report is built of the same pieces (`lib/screens/report_cards.dart`; `reports-look.md` says each of
them): a `ReportPage` of `ReportCard`s with a `ReportHeading` each, in one column on a phone and two on a
tablet; the figures a report opens with on `FigureTiles`; how far a figure moved as a `ChangeTag`; and a
chart's bar as `MeterBar`. A new report takes these and says which card stands in which column. It makes
no card, heading, tile, tag or bar of its own.

- The test reads the code of the ten reports: each asks for the shared pieces, none has a `Card`, a
  heading class or a rule between parts of its own, and neither they nor what they share size a bar
  themselves. A new report is added to the test's list.

## What the menu editor has open is a page of the same cards

A dish, a category, an option group and the page of what the words charge are laid out by `EditorParts`
(`lib/screens/menu_editor/parts.dart`; `menu-editor-look.md`): each of their parts a `ReportCard` under a
`ReportHeading`, as a report's are, in one column or in two that the page itself says. Which of the
editor's two lists is up is said by the app's buttons for one of several (`ExpressiveButtonGroup`), and an
option a dish comes with is a lit button.

- The test reads the code of the four pages: each asks for `EditorParts` and `ReportCard`, none has a
  `Card`, a rule between parts, a heading or a tick box of its own, and no part of the editor has a
  `SegmentedButton`. A new page of the editor is added to the test's list.

## A place with nothing in it says so in its middle

A list a search emptied, a pane with nothing picked for it yet, a list with nothing in it, a screen the hub
could not fill: a quiet sign over a line of words, in the middle of where the content will be.
`MiddleWords` (`lib/screens/middle_words.dart`). Where there is a way out of the empty place (the hub is
asked again, a search is let go) its one button stands under the words.

Every screen says it this way: the list of texts and the room beside it, the menu editor's list and the
room beside that, the menu's costs, Contests, the notes for the shift, the manager's log, the print log,
the orders ahead, the prep list, the drivers' runs, the waitlist, the reservation book, the board of
what is sold out and Points by hand (which headed an empty page with the line until 2026-12-25; its sign
is the one on the button that opens it). No screen has a way of its own to put one line of
words in its middle. Where a screen is not empty but one part of it is (no note is up, over the notes that
came down), the words head that part as a line, as they did.

It is not the loading mark: that says the screen is reading, this says it has read and there is nothing.

The list of checks on the home screen says each way it can be empty like this: no checks are open, no tabs
are open, no to-go order is at the stage that was picked, a search found nothing. Three of the four were a
bare line of grey words, and the fourth told people to "Tap + to start one" long after the + had become the
**Tab** and **To go** buttons under the list.

### A place the hub could not fill

The list of checks, the floor map, the menu of a check and a dish's sheet say it in the same look, with
**Try again** under the words (since 2026-12-24):

- **No hub answered:** "The checks could not be read." (the floor, the menu, this dish). The top bar says
  that the hub is not answering, as it always did; the middle says what that means here.
- **A hub answered and would not give it:** the hub's own words go along, "The menu could not be read. The
  hub said: ...". They are all anybody has to go on. `notRead` (`lib/screens/not_read.dart`) makes both
  sentences, and a tap on a dish whose choices cannot be read, or on a line of the check, says the same.
- **Try again shows that it is reading:** the words give way to the reading mark while the hub is asked, and
  come back if it still does not answer. A press that showed nothing looked like a button that was broken.
- **A sheet stays the size it was meanwhile:** a dish's sheet takes its height from what is in it, so the
  mark stands in a sheet as tall as the words it stands in for (`MiddleWords(snug: true)` is the look for a
  sheet). Nothing moves under the finger that pressed.
- **The place fills by itself** when the hub is back: nobody has to press anything.
- **Nothing is said that nobody knows:** with nothing read yet the list of checks shows the reading mark,
  not "No checks are open". That is for the hub to say.

Before, the list of checks said "No open orders" with no hub answering, the floor map's mark turned for as
long as the outage lasted, the menu said "Menu not loaded:" with the program's own text over a button called
Retry, and a dish's sheet showed that text with no way on but Cancel.

A check is the fifth such place: **This check could not be read. What you add is kept.** with Try again,
where no hub answers and this device has no copy of the check from before (`through-an-outage.md`). With a
copy, the check is shown as it was read and its bar says when.

A price the hub will not give for a dish as it stands (a size that left the menu since the sheet opened) is
said under the total in the dish's sheet, and **Add** waits for a price. Before, the sheet said nothing and
kept the price of what was picked before.

The waitlist, the reservation book and the board of what is sold out are such places too (since
2026-12-24), each with what is its own:

- **The waitlist** with no list to show: the reading mark, then "The waitlist could not be read." with Try
  again. It said "Reading the list…" for as long as an outage lasted. A device that has the list from
  before shows that one, and its bar says that it may be behind.
- **The reservation book, day by day.** Today opens with the book the app last read, with no mark turning at
  every opening. A day nobody read yet shows the reading mark, then "The reservations for tomorrow could
  not be read." with Try again, under the days, which stay to be picked from. It said "No tables are booked
  for tomorrow" of a day it had not read, beside a button that said "Tomorrow · 1". Only today is kept on
  the device; the other days are on the hub.
- **The board of what is sold out** is a box over the screen: "What is sold out could not be read." with
  Try again, and the box stays as tall as it was while the hub is asked again. A dish that could not be
  brought back says why on its own row, in place of the line that row always has, and the rows and Done
  stay where they were. The line goes at the next press. It was a line under the list, which made the box
  taller.
- **The bar does not guess.** With nothing on the screen there is nothing that "may be behind": the bar says
  "The hub is not answering: the list is kept there" (on the book, "the book is kept there"). And a hub that
  answered and would not give the list is not said to be away: the bar has the hub's own words ("This screen
  is not enrolled."), in the colour of trouble, and the list under it stays as it was.
- **A hub older than the screen** is said as every screen says it: the sign of an update over "This hub is
  older than the waitlist. Update the hub for it."

Every such place is drawn by one piece (since 2026-12-25): `NotRead` (`lib/screens/not_read.dart`), which is
`MiddleWords` with the sign of a hub that did not give it, the words, and **Try again** outlined under them.
A screen hands it the words and what Try again does, and nothing else: no screen picks the sign, the colour
of the words or the make of the button. Before, a failed read was drawn five ways: a column of a screen's own
on a dozen screens (the words in red on Location settings and on Printers, a filled button under larger type
on the floor editor, a text button at the top of Points by hand), the reports' own piece, the sign and the
words with no way to ask again on Orders ahead, a prep list and the Runs, and the bare words on the menu
editor.

- **Try again is on every one**, the lists that ask the hub by themselves every few seconds included (Orders
  ahead, a prep list, the Runs): whoever stands in front of the screen wants to ask now. The menu editor had
  its way to read again only in its bar.
- **A press shows at once that the hub is asked** on every screen: the words go and the reading mark stands
  where they were. Today, Online orders and the print log kept their words up until the answer came, so the
  press looked dead; the menu editor did the same; Points by hand showed a thin bar of its own in place of
  the mark.
- **A hub too old for the screen** gets the sign of an update in place of the cloud (`older: true`), and no
  button where asking again cannot help. The floor editor keeps its button: the hub may have been updated
  since. Points by hand was drawn with the cloud and Try again on such a hub until 2026-12-25; the button
  in its bar still reads again.
- **Four places keep a Try again of their own**, each a line of a list or of a card, with no middle to stand
  in: a guest's visits, one paper of the print log, what the hub did not take (in the cloud's card), and one
  check of who paid. A test counts them; a fifth goes into that list with its reason.

- **A box that asks the hub says it the same way** (since 2026-12-25). The box that finds a dish said it
  in red under the typed-in box, with no way to ask again but to close the box and open it. The box that
  picks a ticket to try a print layout on said "No open or recent tickets" when the hub had not answered
  at all. Both have the sign, the words and Try again in the middle of the room their list has. And a press
  the hub would not take in the 86 box of a dish is said in the hub's words alone: it showed the status
  number after them ("This hub is a standby: it takes no changes. (409)").

Not done yet: the words themselves still differ from screen to screen ("The hub is not answering", "Could
not read the report: ...", "... could not be read: no hub answered."), and a report on a hub too old for it
shows the cloud, since a report keeps only its words.

## A message at the foot takes the place of the one before

A passing message at the foot of the screen ("Sent to the kitchen", "Garcia is seated", "Printers saved")
is said one way: `messenger.say(SnackBar(...))` (`lib/screens/say.dart`). It takes the place of the message
that is showing, so the newest is read at once, and none waits its turn (since 2026-12-24).

- **Before**, about fifty places showed a message that waited behind every message said before it, four
  seconds each: three quick taps, and the third answer came eight seconds late.
- **A message with a button** (Undo, Put back, The book) was worse. Flutter keeps such a message up until
  it is tapped (since 3.50), so it never left, and everything said after it from one of those fifty places
  never showed. Each of them says now whether it stays (`persist:`): the four that were written to go after
  their time go again, and the next message takes the place of any of them.
- **The line that says what the hub did not add** (`outbox.md`) is the one that stays until it is tapped.
  The next message takes its place all the same: the cloud's red mark and its card keep the news.
- **A warning is read to its end** (`warning: true`). Nothing cuts it short: what is said while it shows
  waits for it, the newest only, and is said when it has gone. A warning itself waits for nothing. There are
  two, and a test counts them, since each makes the others wait: the allergy warning on a check, and the
  line that a party is at a table while the list or the book could not be told (or had them at another
  table). That one comes from the tap that also says "A8 is Amy's", in either order: said as a plain
  message, one of the two would cover the other.
- **A new warning is a choice.** A message is one when the screen keeps what it says nowhere else and a
  routine line of the same tap could cover it. Where one tap says two plain lines, the second is the one
  that is read.
- **When somebody else signs in**, what shows and what waits is taken away (`hush`), and "Hi Ben" is said.

No file but `say.dart` calls `showSnackBar` or `clearSnackBars`; a test reads `lib/` for it.

## A list to read keeps to a column

A list of words to read and work in (the notes for the shift, the manager's log, the contests, the orders
ahead, the online orders) is not stretched across a tablet: it stands in the middle, no wider than one
column of a report, and the button under it ends where the column does. `ReadingColumn` and
`ReadingColumn.foot` (`lib/screens/reading_column.dart`). On a phone it is the whole width, as it was.
(Orders ahead and Online orders were the phone's list drawn 1,416 across in a Mac window until 2026-12-25,
a price that far from its order; they are 640 now, as a report's column is.)

The manager's log is a card for each day of service, as a note and a contest are cards: the day's name
heads its card and what was written that day stands in it, the newest first, a thin line between two
entries. A day takes little more room than its name over a line did.

How a contest stands ("14 days left", "Ends today") is a tag at the end of its name's line, lit while the
contest runs and plain before and after. Where the name leaves it no room, the tag goes under the name.

## On a phone a pane comes up over its list

Where a wide screen has a list with what is picked beside it, a phone has the one over the other: what is
picked comes up over the list as a screen does over the one before it, and goes back down to it.
`ComesOver` (`lib/screens/comes_over.dart`). The list under it is kept as it was, scrolled where it was,
and takes no tap while it is covered. A conversation over the list of texts, the menu editor over its
list, and the paper of the print layout editor over its rows are this. On a device set to reduce motion it
is there at once.

- The test: no screen keeps a pane-over-list or an empty place of its own (`class _ComesOver`,
  `class _Middle`), both screens ask for the shared ones, and the print layout editor's paper comes over
  with `ComesOver`.

## The sign-in screen asks for the PIN once

The words over the dots ask for it: **Enter your PIN**, or **Enter your PIN, then OK** where the location
has a PIN wait for OK (`docs/location-settings.md`, "Auto-confirm PINs").

The line under the camera's picture is the camera's and the time clock's: "Look at the camera, or tap your
PIN", a tag nobody enrolled, "Tap your PIN for the time clock". With nothing of theirs to say it is empty.
Its room of two lines is kept all the same, so what the camera says later moves nothing under it.

## Words on a colour can be read

Words of the usual size stand at least 4.5 to 1 from the colour behind them, in the light look and the dark
one, in each of the five colours of Display & theme and with high contrast. (4.5 to 1 is the measure the
accessibility rules use: black on white is 21 to 1, and two colours that are the same are 1 to 1.)

Two things follow from it that are easy to get wrong:

- **A table's ring is not a ground for words.** The colour of a table's ring on the floor map (blue for
  seated, amber for a course held, green for all fired) is half way between light and dark, so neither
  light words nor dark ones can be read on it (about 2.9 to 1 in the light look). The server's name on a
  table stands on the colour the table's own words are written in, with the table's fill as its ink
  (`lib/screens/floor/table_words.dart`).
- **A wash under words goes away from the words.** The pill a kitchen ticket's minutes stand in is a
  darker wash of the ticket's head. Where the words are white (a late ticket in the light look) the wash
  is still dark: a white wash under white words left them 4.1 to 1 (`lib/screens/kitchen_screen.dart`).

A control that cannot be pressed yet is drawn faint on purpose and is not held to this.

**A sign is seen at 3 to 1.** A sign with no words in it (a tick, an arrow) needs less than words do, and
3 to 1 is the measure for it. The green of a fired dish's edge is 2.9 to 1 on a card in the light look, so
it is no colour for a sign on a card: the tick beside "Nothing wasted" in the waste log, and the one beside
"every check is closed and paid" in the day's report, are drawn in the green of good news, the one "up" has
in a report (`movedInk`), which is dark in the light look and light in the dark one.

**What is measured is what stands on the colour.** A row of a list that lies under a round button is not
on the button: the first sweep read the arrow of such a row against the **To go** button's colour (3.0 to
1) and took it for the button's own sign, which is white on it (6.6 to 1).

## Every screen is drawn in every look and size

`apps/pos_app/test/every_look.dart` lists every screen and box the stand-in hub can fill (the floor, the
list of checks, a check, the menu in English and in Chinese, pay, the waitlist, the book, deliveries,
texts, a kitchen screen, the boards, the settings and the reports), filled as on a busy evening: a check
at every second table, to-go orders and deliveries, a long menu with long names in both languages, and a
guest whose name is forty letters long. `every_look_test.dart` opens each of them on a phone (390 by 844),
a small phone with large type (320 by 568 at 1.3), a tablet upright and on its side, and a Mac window wide
and narrow, in the light look and in dark with high contrast, and the screens of the floor in every colour;
it fails on anything Flutter reports while drawing. **A new screen or box goes on that list**, with what
fills it.

What it reports that is known and left is named in the test (`known`), with the reason. A test draws every
letter as a square, wider than a device's letters, so a spill it reports is a lead: draw the picture with
real fonts before calling it a fault.

## What is tested

`apps/pos_app/test/one_look_test.dart` holds each of these: the two scans of `lib/` for a plain route and
a centred ring, a pushed screen with and without motion, a reading screen's mark, the twelve keys of both
pads compared key by key in light and dark, the erase key, a key under a finger, the box's pad and the
keyboard, a PIN on its way, the box on a small phone with large type, the scan for a tick, the scan for a
tick box and a ticked line of a menu, the list of files that draw a tick, a switch's thumb, the scans of
the menu editor's pages and of a pane or an empty place of a screen's own, the count of joined buttons told
to show no tick, the print layout editor's paper under its slot and over its editor, and the sign-in's one
line with a PIN sent at its last digit and with one that waits for OK. `grow_in_test.dart` holds the
tint and a chart's bar, `kitchen_screen_test.dart` the marks of a kitchen screen, and
`report_cards_test.dart` the pieces of a report. `menu_editor_look_test.dart` and `texts_look_test.dart`
hold the pane over its list and the words in the middle on their screens. `carry_back_test.dart` holds the
words in the middle with their button, the scan for a screen's own way to say one thing, the empty Contests,
notes and log, the column on a tablet and on a phone with its button, the tint of a board's rows and of the
band under a note, a contest's tag lit and plain and under a long name, the log's card for each day, and the
print log's paper coming out of its slot. `reading_nothing_failed_test.dart` holds the list of checks, the
floor map, the menu of a check and a dish's sheet while they read, with nothing in them, and when no hub
gave them or one would not. `list_book_board_test.dart` holds the same for the waitlist, each day of the
reservation book and the board of what is sold out, with what their bars say and a dish that could not be
brought back. `say_test.dart` holds a message at the foot: one after another, a burst, one with a button, a
warning and what waits for it, and the scans for a message shown any other way. `not_read_test.dart` holds the
one piece for a place the hub could not fill (its sign, its words, its button, an older hub, a dialog),
thirty screens opened with no hub answering, each saying so with that piece and showing the reading mark at
a press on Try again, the floor editor and the waste log on a hub too old for them, and the scans for a
screen that draws the sign or writes a Try again of its own. `every_look_test.dart` holds every screen
and box drawn at six sizes with nothing reported, the screens of the floor in every colour, the server's
name on a table and a ticket's minutes at 4.5 to 1 in all twenty looks, and, in the same twenty, the waste
log's tick at 3 to 1 and the sign and the word on each round button of the list of checks at 4.5 to 1.
`look_leftovers_test.dart` holds the two lists in their column on a tablet and in a Mac window and at the
whole width on a phone, Points by hand on a hub too old for it (the sign of an update, no Try again) and
with nothing in it, and what the first sweep left on the board of what is sold out and in a terminal's
Settings (`how-much-fits.md`, `nothing-shifts.md`).
