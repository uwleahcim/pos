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
(`lib/screens/expressive.dart`), in the middle of where its content will be. It comes up once the wait has lasted
0.2 seconds: what is there sooner, as nearly every page is on the restaurant's network, comes up with no blink of
a mark before it (`nothing-shifts.md`, "How a screen opens").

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
  sign-in's keys are 62 high. The box's are 52 (since 2026-12-27; they were 31, less than a finger needs), and 44 on
  a small phone, on a Mac and on a phone held sideways, where the pad stands beside the line and not under it
  (`how-much-fits.md`, "Typing on a phone held sideways"), so that all twelve are in sight with the sentence and
  the line, with large type too. It is the same key at two sizes, and the pad says the size, not the key.
- **While a PIN is being sent no key takes a tap**, on either pad.
- **The box shows one set of digits.** Its line asks an iPad, an iPhone and an Android device for no keyboard
  (`TextInputType.none`): until 2026-12-27 the device's own rose under the box as well, with the same digits once
  more, over half of a phone, and pushed the box up. A keyboard on a cable or paired, and a badge reader, type
  into the line as before. Every other line in the app has the device's keyboard.
- **In a box the pad takes no keyboard focus**: the line keeps the keyboard while keys are tapped, and Tab
  goes from the line to Cancel.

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

## The cards of the settings

This device's **Settings** and **Location** are rows on cards that belong together (`ExpressiveCardGroup`,
`lib/screens/expressive.dart`). Whatever a row holds, one line goes down the page:

- **The signs stand under each other, in the accent color, and the names under each other beside them**, all in the
  letters of a row. What stands in a row keeps `ExpressiveCardGroup.side` (18) from the card's sides.
- **A setting that is more than a row** (buttons to pick from under it, as **This screen opens on**) has its name as a
  `SettingName` (`lib/screens/settings_pane.dart`): the same sign, the same place, the same letters.
- **Two cards of one section are one group.** A card of its own inside a section has other corners and another gap.

Until 2026-12-29 the names on this device's Settings began at three places, in two sizes and two weights, a sign was
gray on one card and in the accent color on the next, and two settings had no sign at all: each card had been made by
itself, and nobody had ever seen them all switched on under each other (`test/all_set.dart`, below).
`test/look_leftovers_test.dart` measures every sign and every name on both pages.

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

**That a search found nothing has one sign**, the crossed out magnifying glass (`Icons.search_off`), over words that
name what was looked through: "No dish on the menu is called that.", "No conversation has that in it.", "No check
matches." No search leaves its place blank: the menu's own did until 2026-12-28, and so did the box that asks which
dish another one goes with. `from_the_top_test.dart` looks for the sign on every list with a search.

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
**Try again** under the words (since 2026-12-24). Every screen says it in the same words too (since 2026-12-27):
what is not there, and why. "The sales report could not be read. The hub is not answering." `notRead`
(`lib/why_not.dart`) makes the sentence, and a tap on a dish whose choices cannot be read, or on a line
of the check, says the same.

- **No hub answered:** "The hub is not answering." Where the screen's bar says that in words already ("The hub
  is not answering: the list is kept there"), the middle leaves it out (`said: true`): the waitlist, the
  reservation book, Deliveries, Texts and a check. The home screen's bar has a red cloud and no words.
- **The hub is there and failed on this one thing:** "Something went wrong on the hub." It is not called away.
  Whoever reads "not answering" goes to look at a hub that works, and the next screen does too.
- **The hub would not give it:** its own words go along, "The hub said: At most 92 days at a time." They are all
  anybody has to go on. No screen shows the program's word for a refusal ("sign_in") where the hub gave a
  sentence.
- **The hub gave something this app cannot read, or knows no such thing:** "The hub and this app may be of
  different versions." A page that came after the hub's version says which it is ("This hub is older than the
  kitchen times. Update the hub to see it here.").
- **The page stands on a manager's PIN, and its hour is over:** "The manager's hour here is over: go back and open
  Location again."
- **Try again shows that it is reading:** the words give way to the reading mark while the hub is asked, and
  come back if it still does not answer. A press that showed nothing looked like a button that was broken.
- **A box stays the size it was meanwhile:** a dish's sheet takes its height from what is in it, so the mark
  stands in a sheet as tall as the words it stands in for. Nothing moves under the finger that pressed.
  `BoxNotRead` does both, the mark and the words, for every box that reads something first: a dish's sheet, the
  board of what is sold out, who paid a check, and what a dish costs or sells for in Dishes sold.
- **The place fills by itself** when a hub answers again: nobody has to press anything. Since 2026-12-27 on
  every screen. The screens of the floor did so from the start, since they ask every two seconds. 27 of the 57
  screens had asked once: Sales, Today, the day report, Location, Printers and the menu editor went on saying
  "The hub is not answering" long after it did, until somebody pressed Try again on each.
- **One call lost on its way** with the hub there is asked for once more after two seconds, by itself, whatever else
  the page asked for and got meanwhile (`which-backend.md`, "For whoever changes this").
- **A row that only tells how things stand leads on, whatever became of its answer** (Online orders, Contests and the
  time clock in the list of reports): the page behind it reads for itself, and says what is the matter.
- **A small thing among others that is a call of its own** (a picture in a text, what a file is, a page of a PDF, a
  video's still, what a link leads to) is an `AskedFor` (`lib/screens/asked_for.dart`): asked for as it comes up, once,
  however often what is around it is drawn; again by itself like the rest; and by a tap on it. It keeps its room and its
  words until there is something else to say, with the mark turning in the place of its icon.
- **What a hub refused is asked for again by hand alone**, and so is what it failed on: it would say the same.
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
kept the price of what was picked before. A price that the hub gave and this app cannot read is no refusal: the
dish goes on at the menu's own price, marked "estimated", as it does where no hub answers.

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

**Deliveries and the pickup board** are such places since 2026-12-27. Both open with the open orders as this
device last read them, so nothing turns at an opening and an outage leaves them their last picture. On a device
that has read none, Deliveries says "The deliveries could not be read." with Try again, and the board says "The
orders could not be read. The hub is not answering." at its foot and nothing under its two titles. They said
"Nothing is waiting to leave." and "Nothing is ready yet." before any hub had answered, over orders that stood in
the list of checks.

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
  button: the same hub would say the same. An update restarts the hub, so when a hub comes back the place asks
  again by itself, and whoever updated it and went back to look finds the screen filled (since 2026-12-27).
- **A row that was opened** has no middle to stand in: a guest's visits and a paper of the print log are said in
  a line of small words with Try again beside it (`NotRead.line`, since 2026-12-27), and are filled by themselves
  after an outage like every other place. One Try again is a button of its own still, what the hub did not take
  (in the cloud's card): it sends, and does not read. A test counts them.
- **A box that asks the hub says it the same way** (since 2026-12-25). The box that finds a dish said it
  in red under the typed-in box, with no way to ask again but to close the box and open it. The box that
  picks a ticket to try a print layout on said "No open or recent tickets" when the hub had not answered
  at all. Both have the sign, the words and Try again in the middle of the room their list has. And a press
  the hub would not take in the 86 box of a dish is said in the hub's words alone: it showed the status
  number after them ("This hub is a standby: it takes no changes. (409)").

`test/back_by_itself_test.dart` opens every screen with no hub answering, and with a hub too old for all of it,
and wants each of them filled a moment after a hub that has it is there, with nobody touching it.

Before, "the hub is not answering" was said in seven ways, mostly without what was missing. A hub that failed on
one report was said to be away on every screen, ten screens showed the program's own word for a refusal, and Runs,
Orders ahead and a prep list called every refusal an outage. `test/why_not_read_test.dart` opens every screen on a
hub that is away, that fails, that refuses, that is too old and whose PIN has run out, and reads what each says.

**What is on the screen stays when it cannot be read again**, and the edge of the screen says why (`whyNot`): "The
hub is not answering", "Something went wrong on the hub", or what the hub said. A list says it in its bar, a check
with the time it was read ("Something went wrong on the hub: this check is as read at 7:41 PM"), the kitchen's
screens after "May be behind.", the pickup board at its foot after "This board may be behind.", and the guest
display at its foot, small. Until 2026-12-27 the last three and a check called every failure an outage.

**So does a page that is read by hand** (since 2026-12-27): the reports, the guest list, the hours, a check's history,
the prices that changed and those that wait for a day, and the waste log. **Read again** that comes to nothing leaves
the page up. The bar turns the colour of trouble and says why, in the room under its title (in fewer words on a narrow
one: `how-much-fits.md`, "A top bar on a phone"), and the page is read by itself once a hub answers. Thirteen of them
had put "could not be read" in the place of the report, so one press on a bad stretch of Wi-Fi cost the reader the
page.

- The bar is one piece with the button in it, `readBar` (`lib/screens/read_bar.dart`), and a new page takes it.
- Other days are another page: they are read under the mark, and say in the middle that they could not be read. The
  figures of these days never stand under the name of those.
- **The menu editor** says it of a **Reload** that failed, where it said nothing. On a phone it stands in the line of
  the revision. What is typed there and not saved is kept: Reload asks "Reload without saving?" first, as leaving
  does. It took everything typed with it until then, one sign away from Save.
- **The notes for the shift and the manager's log** are read again after something was written in them, and the log when
  a word is looked for. They say it in the bar as well. The notes had a line over the list, which moved every note
  down; the log went on saying it with the hub back, until somebody looked for something else.
- `test/read_again_test.dart` presses it on every such page with a hub that is away, that fails and that refuses, and
  `test/back_by_itself_test.dart` takes the hub from under every screen of the app and wants nothing said of it a
  moment after it is back.

### A press that came to nothing

A press that asks something of the hub (Save, Send, Print, Seat, Undo) and comes to nothing says why, and what that
leaves as it is, in the same words on every button (since 2026-12-27). `notDone` (`lib/why_not.dart`) makes the
sentence out of the same kinds of why:

- **No hub answered:** "The hub is not answering: nothing was saved."
- **The hub is there and failed on it:** "Something went wrong on the hub: nothing was saved." Pressing again is
  worth a try, and the hub is not what needs looking at.
- **The hub would not:** its own sentence and nothing else, "That name is taken." It says what to do about it.
- **The hub has it, and its answer was lost on the way** (slow Wi-Fi): "The hub took too long to answer. It may be
  done all the same: try again to be sure." Nobody can say that it was not done, and pressing again does no harm:
  what is saved is saved once however often it is sent (`hub-reliability.md`). What would be done a second time (a
  print, a text), and what would be refused the second time for the first (somebody added to the staff), says
  "look before trying again" instead. The app knows this of a call that left for a hub which was there
  (`ApiException.unsure`, `which-backend.md`); in an outage that is known nothing left, and nothing was saved.
- **What was typed stays** where it was typed, for the next press.

Before, some 45 buttons said it in five wordings of their own ("No hub answered, so it is not saved", "The hub
cannot be reached right now"), and each of them said so of a hub that was there and had failed too. The sample of a
bill, of a layout and a printer's test showed the program's own text when an answer was late: the hub's address,
and "it may still have gone through". `test/why_not_read_test.dart` reads the code of the app as well: no screen
writes such words by hand, and none shows the program's own.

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

A list of words to read and work in (the notes for the shift, the manager's log, the contests, the waste
log, the orders ahead, the online orders) is not stretched across a tablet: it stands in the middle, no wider
than one column of a report, and the button under it ends where the column does. `ReadingColumn` and
`ReadingColumn.foot` (`lib/screens/reading_column.dart`). On a phone it is the whole width, as it was.
(Orders ahead and Online orders were the phone's list drawn 1,416 across in a Mac window until 2026-12-25,
a price that far from its order; they are 640 now, as a report's column is. The contests and the waste log
had a width of their own, 760, until 2026-12-27.)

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

## A box has one shape

How far a box stays from the edge of the screen, how wide it is and where its words begin is said once, in the
theme (`dialogTheme` in `lib/screens/theme.dart`), and a box that opens says none of it for itself. Until
2026-12-27 forty of them did: on a phone some boxes were 358 across and some 310, the words under a title
began at 16 or 20 where the title begins at 24, and on a tablet and a Mac a question was one line as wide as
the name of the dish in it.

- **On a phone** a box stands 16 from each side of the screen, whatever is in it.
- **On a tablet and a Mac** it is 560 wide at the most, so its words are read in short lines. What fills a box
  asks for `boxWidth` (`lib/screens/compact.dart`): that is the 560 less the 24 at each side.
- **A box that holds a page of settings** (a fee's zones, what a point is worth, the lines of the guest
  display) may be 688 wide on a tablet on its side and a Mac: `constraints: roomyBox`, and what is in it asks
  for `roomyWidth(context)`.
- **A picture, a page of a document and a film** may have the whole window: `constraints: pictureBox`. The
  device's calendar for some days (`showDateRangePicker`) is told the same with `builder: wholeWindow`.
- **Its words begin where its title begins**, 24 from the edge, and 24 stand between the last of them and the
  buttons. With large letters Flutter makes the 24 less by itself (19 on a phone with large type), and a row that
  goes from edge to edge of a box, to light up whole, keeps the same with `boxSide(context)`
  (`lib/screens/compact.dart`): with 24 of its own it began 5 further in than the title over it.
- **The label of a field stands on the field's own edge**, half above it. Where that field is the first thing in
  what scrolls, the list begins with 8 of room, or the label is cut through its middle. A field stands 8 under the one
  over it, and **12 under words**, the help under another field too, in a box as on a page: with 8 the label was as far
  from gray words as their own lines are from each other, and "Up to" was read as the end of the sentence over it.
- **What a long box is closed with stays in view** (`FootInView`, `lib/screens/foot_in_view.dart`): it stands between
  what scrolls and the buttons. In the sheet of a dish with choices, how many and what they come to stood at the end,
  under everything there is to pick, so on every device it opened with neither in sight, with a grey Add, and with
  nothing that said "Choose rice". Where a phone's keyboard leaves next to nothing, it scrolls with the rest.
- **What has to be known before anything is changed is said first**, under the title: that a dish the kitchen has is
  voided by a change stood at the end of its sheet too.

Four boxes keep a measure of their own, each for a reason named in the test: a booking taken while the phone
is on the line starts under the call's strip, the keys of a PIN fit a small phone with its keyboard up, the
bar beside a long preview of new prices stands beside the words, and two lists of the print layout editor
light a row from edge to edge under the finger.

## A sheet from the foot of the screen

What a tap asks to be picked from a short list (who serves a table, which printer, what is done with a booking), or
what there is to know of one thing (an order's calls, a dish week by week), comes up from the foot of the screen.
Twenty places open one, all of them with `showSheet` (`lib/screens/sheet.dart`):

- **It is as wide as a phone, and 640 on a tablet and a Mac**, the column every list has there, however short its
  words are. "Who serves A8?" was as narrow as its three buttons. The one list that says its own width is the
  prices of a delivery (440), where a price is read beside how far it reaches.
- **It has its handle over it, its heading in one size, and what is in it begins at its left edge.** There is no
  cross: a tap over it, a pull down, or Esc puts it away.
- **It is as tall as what is in it, up to a strip of the screen over it**, and what is in it scrolls. (The weeks of
  a dish are read while the sheet comes up: that one has its height from the start, so nothing grows under a
  finger.) Four sheets could not grow past half the screen and three did not scroll: on a small phone with large
  type "New check at this table" was out of reach where a table had two checks, and so was the last row of a
  picture for a text.

## A box closes itself once the hub has it, and nothing else

A box that is saved tells the hub first and closes when the hub has it: `closeBox(context, saved)`
(`lib/screens/close_box.dart`). It closes that box, whatever happened while the hub was being told.

- **Something was opened over it meanwhile**, the times of a booking say: that goes with it, with nothing
  picked. Until 2026-12-28 the box closed what was on top. The times went, and the box stayed on the screen:
  the table was booked, and neither Save nor Cancel could be tapped any more.
- **It was left meanwhile**, with Cancel, the phone's Back, or somebody else's badge: nothing is closed. Until
  then the page under it could close in its place.
- **It was closed in the moment it closes itself.** The time clock's card goes by itself after half a minute:
  tapped away right then it closed twice, and the second time took the screen under it.

No box that waited for something, or that closes by itself, calls `Navigator.pop`; a test reads `lib/` for it.
(A button that closes a box at once, Cancel or a pick from a list, still does.) That a box which waits for the
hub before it opens opens once, and over nothing else, is in [a-second-tap.md](a-second-tap.md).

## One clock, one way to write a day

A time is written **6:05 PM** and a day **Nov 21**, or **Sat, Nov 21** where its weekday helps. Until 2026-12-27
the app said "sent 18:42" over a dish and "4:05 PM" in the notes of the shift, the bill of a check was stamped
"6:42 PM" and the kitchen's ticket of the same check "18:42", a customer was texted "around 18:40", and one
Saturday was "Sat 21 Nov" in the book and "Sat, Nov 21" in a list of new prices.

- **The app writes a time as the device does.** An iPad, a Mac or a tablet whose 24-Hour Time is on (in the
  device's own settings) shows "18:05" everywhere in the app; each device goes by its own.
- **What the hub writes is always 6:05 PM**: tickets, bills, labels, the pack sheet, the prep list, the day's
  report, texts to customers, and the messages about online orders. So the preview of a paper on a screen says
  it too, whatever that screen's device is set to.
- **A day of another year has its year** ("Nov 21, 2025"). In a list of what was, a time of today stands alone,
  and before it come "yesterday 6:05 PM" and "Nov 3, 6:05 PM". Yesterday is counted by the calendar: the night
  the clocks go forward is an hour short, and the day before it is no less yesterday.
- **An hour that is a round one is short** where there is little room: "5 PM" over a bar of a chart, "2 PM to
  5 PM" in the hours of a slow time.
- **On a table of the floor map** the time it is booked for is "6:30", without AM and PM: the table is small, and
  what is read out to somebody who cannot see it says "booked for 6:30 PM".
- **A length of time is "45 min", "1 h" or "1 h 5 min"**: the wait a party is told, a shift, a run, a time button of a
  to-go order, how long ago a dish was sent (from two hours on; until then in minutes, which is what the table counts).
  Until 2026-12-29 the same hour and five minutes was "1 h 05" on the waitlist, and an hour was "1 h 0 min" on a dish
  taken off a check and "1 hr" on a button. A timer beside a limit that is set in minutes (a ticket on a kitchen
  screen, the badge of a table) counts in minutes however many they are, and a sentence may write them out ("15
  minutes longer").
- **How long ago something was**, where a line says how fresh a thing is: "just now", "4 min ago", "3 h ago", and from
  a day on its day, "yesterday" or "Nov 3".
- **A time, a day and a length of time stay in one piece** where a line ends. The rows of the list of checks said "ready
  7:34" and "PM" under it, five in a row on a phone. A row or a sentence with one in it, which may need more than a line,
  is an `UnbrokenText` (`lib/screens/unbroken_text.dart`), a `Text` in all else; a hint in a field, or room that is
  measured, takes `unbroken(…)` of `lib/words.dart`. A day of another year is one with its year ("Nov 21, 2026"), and its
  time another: the two together are wider than a row of a small phone. `words_whole_test.dart` looks at every screen for
  one that is broken. A test finds texts with `find.bySubtype<Text>()`: `find.byType(Text)` passes over these.

What is not written so, and why: the stamp at the foot of a paper ("2026-11-16 18:42:07"), which a paper is found
by; a text in Chinese, where a time is written to 24 hours; a day on a paper in capitals ("SAT NOV 21"); what a
screen and the hub tell each other ("18:30", "2026-11-21"); what `hubctl` prints in the hub's own terminal.

In the app the words are made in `lib/clock.dart` and nowhere else (a length of time by `lengthWords`), on the hub in
`pos/localtime.py` (`clock_words`, `time_words`, `day_words`). A booking's own time (`time`, "18:30") is what the hub
is told: a screen shows `clock`.

## A sum has its comma

"$1,250.35", on every screen, as on the paper the printers write. What the hub sends is "1250.35" and stays so where
it is counted; where it is shown it goes through `dollars` or `grouped` of `lib/money.dart`. The sweep over every
screen (`test/every_look.dart`, `handWritten`) says which sum of a thousand or more stands without it.

## The words are spelled as in the United States

"Favorite", "color", "organization", "recognized": on every screen, on paper and in what the hub answers.
"Cancelled" keeps its two l's, which are used there too. The guides and the names in the code are spelled as they
were written. Two scans hold it: `test/american_words_test.dart` in the app, `tests/test_american_words.py` on the
hub.

## The sign-in screen asks for the PIN once

The words over the dots ask for it: **Enter your PIN**, or **Enter your PIN, then OK** where the location
has a PIN wait for OK (`docs/location-settings.md`, "Auto-confirm PINs").

The line under the camera's picture is the camera's and the time clock's: "Look at the camera, or tap your
PIN", a tag nobody enrolled, "Tap your PIN for the time clock". With nothing of theirs to say it is empty.
Its room of two lines is kept all the same, so what the camera says later moves nothing under it.

## What a colour says

Three colours say something, and they say the same in each of the five colours of Display & theme:

- **Green is good news**: a ticket that printed, somebody who clocked in or was known by their face, "up" in a
  report, every check closed and paid, a dish the kitchen has. And **Comp**, beside the red of **Void**, while
  dishes are carried over the check.
- **Amber is for somebody to look at**: a ticket that printed at the second try or at another printer, a bag that
  came back, a driver who has not taken the order yet, a dish of which a few are left, what is wrong with the
  online orders or the texts while they still work, a table or a ticket whose time is near.
- **Red is trouble**: what did not print, no order coming in, a time that is past. And what takes something off
  or throws it away.

The app writes them on its own ground with `goodInk` and `markedInk` (`lib/screens/theme.dart`) and the theme's
`error`; as a fill they are `fired` and `waiting` of `PosColors`, each with its own ink, and `errorContainer`.

A colour of Display & theme also has a third colour of its own, and that one says nothing: it is crimson in the
first, green in the second, blue in the third. It only sets a few things apart (**New** on an online order,
**online** on a booking, **CHANGED** on a kitchen ticket). Until 2026-12-27 good news and warnings were drawn in
it, from when the app had one colour and its third was green: a ticket that printed carried a crimson tick, and
**Comp** and **Void** were two reds side by side.

**In a box and in a sheet, words in the first colour of the look (blue, as the app comes) are pressed**: "Add a
price", "Cancel". A heading there is black, and so is the name of a group of buttons. Until 2026-12-27 twenty-six of
them were blue ("What earns", "Slow days", "What happened to it") and looked like a button that did nothing. The
label of a field that is typed in is blue as well, and so may a sum be. A page of the settings and a report keep
their blue headings, each over a card of its own.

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
"every check is closed and paid" in the day's report, are drawn in the green of good news (`goodInk`), which
is dark in the light look and light in the dark one.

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
it fails on anything Flutter reports while drawing. **A new screen goes on that list**, with what fills it.

**A page that stays empty until somebody fills it is on the list twice**: as a restaurant has filled it, and as it is
on its first day. The printers, the restaurant's details, the waste log, the notes for a shift, the manager's log,
points by hand, the prices that wait for a day and the prices that changed stood on it empty alone until 29 December
2026, and an empty page fits everywhere. Filled, the printers' page cut the address off the printer that steps in for
another, let the name of a long station fade out on a small phone, and had half of what a finger needs to pick a
station by.

**And a restaurant that has everything set up is on it too** (`test/all_set.dart`): Location and this device's Settings
with every switch on and every list filled, the reports with something in each, an evening of $12,000 on Today and in
the day's report, a waitlist and a book on which some came and some left. A page where half of the rows say "none" or
"off" shows nobody that a line is too long for it. A new setting is turned on there, in the longest words it can say.
Five boxes behind the rows of Location begin empty as well (the screens, the hub's keys, points, the bill, what tickets
leave out): they stand on the list of boxes empty, and once more on that restaurant.

What opens from those screens is on a second list, `every_box.dart`: 116 boxes, sheets and pages (what a
row of Location opens, what a tap on a dish, a table, a booking or a person opens, the menu editor's pages,
a call that rings). `every_box_test.dart` opens each the way a finger does and draws it on a small phone
with large type, on a phone in dark with high contrast, on an upright tablet and in a wide Mac window. Each
says which words must then stand on the screen, so a box whose button is gone fails too.

The questions are on a third list, `every_question.dart`: 69 small boxes that ask before something is thrown
away, that take a name or a number, or that open on a page which is itself two taps down (a key of the hub's taken
off, a delivery taken back from its driver, a logo for the papers). They are opened by a tap too, and drawn on a
phone in dark with high contrast, and on the two phones where a box has the least room: 320 by 568 with large type,
and the same phone on its side (`words_whole_test.dart`).

**A new box goes on one of the two lists**, and the test says so if it does not: every place in `lib/` that makes a
box has to have made one by the time all the scenes were opened. Until 28 December 2026 nothing said so, and 67
boxes had never been drawn by a test. Opened and looked at, they showed 25 questions that could not scroll, the longer
ones cut at their foot on a phone on its side with nothing to say so, stripes across the box a face is enrolled in,
labels that ended in "…", and a wrong price (`modifiers.md`, "Prices").

A test draws every letter as a square, wider than a device's letters, so a spill it reports is a lead: draw the
picture with real fonts before calling it a fault.

## What is tested

`apps/pos_app/test/one_look_test.dart` holds each of these: the two scans of `lib/` for a plain route and
a centred ring, a pushed screen with and without motion, a reading screen's mark, the twelve keys of both
pads compared key by key in light and dark, the erase key, a key under a finger, the box's pad and the
keyboard, a PIN on its way, the box on a small phone with large type (how tall its keys are on each screen, that
all of the box is in sight and that no keyboard of the device rises is `pin_box_keys_test.dart`), the scan for a tick, the scan for a
tick box and a ticked line of a menu, the list of files that draw a tick, a switch's thumb, the scans of
the menu editor's pages and of a pane or an empty place of a screen's own, the count of joined buttons told
to show no tick, the print layout editor's paper under its slot and over its editor, and the sign-in's one
line with a PIN sent at its last digit and with one that waits for OK. `grow_in_test.dart` holds the
tint and a chart's bar, `kitchen_screen_test.dart` the marks of a kitchen screen, and
`report_cards_test.dart` the pieces of a report. `box_shape_test.dart` holds how wide a box is and how far
from the edge it stays, on two phones, a tablet and a Mac, Flutter's own boxes for a day and a time, and the
list of the boxes that measure anything for themselves; `every_box_test.dart` fails on words that begin
further out than their title, on buttons that touch the row over them, on a field that touches the one over it or
stands right under words, on a first label that is cut, on a sheet as narrow as its words and on blue words that nobody can press.
`sheet_test.dart` holds how wide and how tall a sheet is in five windows, and the scan for one opened any other
way.
`clock_words_test.dart` holds how the app writes a time and a day, on a device of either setting and over the
night the clocks go forward, and the scans for a file that writes one by itself; the hub's
`tests/test_one_clock.py` does the same for paper, texts and sentences.
`what_a_color_says_test.dart` holds green, amber and red in all twenty looks, the places that say something in
them, and the scan for a screen that uses a colour's third colour.
`menu_editor_look_test.dart` and `texts_look_test.dart`
hold the pane over its list and the words in the middle on their screens. `carry_back_test.dart` holds the
words in the middle with their button, the scan for a screen's own way to say one thing, the empty Contests,
notes and log, the column on a tablet and on a phone with its button, the tint of a board's rows and of the
band under a note, a contest's tag lit and plain and under a long name, the log's card for each day, and the
print log's paper coming out of its slot. `reading_nothing_failed_test.dart` holds the list of checks, the
floor map, the menu of a check and a dish's sheet while they read, with nothing in them, and when no hub
gave them or one would not. `list_book_board_test.dart` holds the same for the waitlist, each day of the
reservation book and the board of what is sold out, with what their bars say and a dish that could not be
brought back. `before_the_first_answer_test.dart` holds Deliveries and the pickup board from their first frame with
what was read before, and with nothing read while the hub is asked, does not answer or refuses. `say_test.dart` holds a message at the foot: one after another, a burst, one with a button, a
warning and what waits for it, and the scans for a message shown any other way. `not_read_test.dart` holds the
one piece for a place the hub could not fill (its sign, its words, its button, an older hub, a dialog),
thirty screens opened with no hub answering, each saying so with that piece and showing the reading mark at
a press on Try again, the floor editor and the waste log on a hub too old for them, and the scans for a
screen that draws the sign or writes a Try again of its own. `every_look_test.dart` holds every screen
and box drawn at six sizes with nothing reported, the screens of the floor in every colour, the server's
name on a table and a ticket's minutes at 4.5 to 1 in all twenty looks, and, in the same twenty, the waste
log's tick at 3 to 1 and the sign and the word on each round button of the list of checks at 4.5 to 1.
`close_box_test.dart` holds a box that closes itself, with a picker over it and left meanwhile, and the scan for one
that closes any other way.
`look_leftovers_test.dart` holds the two lists in their column on a tablet and in a Mac window and at the
whole width on a phone, Points by hand on a hub too old for it (the sign of an update, no Try again) and
with nothing in it, and what the first sweep left on the board of what is sold out and in a terminal's
Settings (`how-much-fits.md`, `nothing-shifts.md`).
