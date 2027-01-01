# Motion

The owner, 2026-12-04: "Animations should be used to help guide function." This page says what moves in
the app, what each move tells the person at the screen, and where the code for it is. The rules every move
is held to are in `nothing-shifts.md`, "Motion": somebody asked for it, it says where a thing came from or
where it went, it is short, and a device set to reduce motion gets none of it. The two screens nobody works
at, the guest display and the pickup board, have a rule of their own, under "What comes to a screen that is
watched" below.

## A screen comes out of what was touched

A check opened from the list of checks comes out of its own row. A check opened from the floor map comes out
of its table. A report comes out of its line on the list of reports, and Settings out of its button. Going
back, the screen goes into the same thing again, wherever that stands by then, which shows where to find it
the next time.

- The screen's edges go from the edges of what was touched to the edges of the screen, in about a third of
  a second, and back faster. The screen is laid out once, at its own size, and drawn smaller on the way: a
  word on it is not laid out twice.
- It stands on a ground of its own from the first moment, so the list under it never shows through its
  words while they fade in.
- **Nothing under it moves.** The list, the map and the bar stay where they are.
- **It is as large as its window at every moment**, on the way and after: a window made larger or smaller
  while the screen is open takes the screen with it (`window-size.md`).
- **With the keyboard** it comes out of the row that had the focus when Enter or the space bar went down.
- **A screen nothing was touched for** rises a little and fades in, as every screen did before.
- **A screen opened by a button in a box or on a sheet** comes out of that button, while the box goes.
- **Where the opener is gone by the time the screen leaves**, the screen sinks and fades as before: a check
  that was paid is off its list, and there is nothing to go back into. A check's row in the list of checks
  has a key of its own (`order-row:<id>`), so the screen never goes into the row of another check that has
  taken its place.

`PosPageRoute` (`lib/screens/theme.dart`) does it for every screen the app pushes; no screen asks for it.
`OpenedFrom` (`lib/screens/opened_from.dart`) sits once around the whole app (`main.dart`) and keeps what
was touched last: the thing under the finger that the arrows could also have reached, as `TapTakesFocus`
finds it. A touch on nothing forgets it, and the screen that opens takes it, so a second screen opened
with no touch between does not come out of the same place. A touch stands for what it opens for three
seconds, long enough for the hub to answer a tap: a screen the app opens by itself later (an order for a
call picked up on the desk phone) does not come out of a button somebody happened to touch before.

## What a tap opens under its line unfolds

A row that opens in place (the rest of a guest, a server's other figures, a dish's sizes and options, a
print's paper, the parties seated earlier, the reservations that are over, the deliveries finished today,
the settings of a row in the print layout editor) comes out from under its line, top down, and goes back up
into it. The lines below go down and come up
with its edge.

- **Only the edge moves.** What is on it neither fades nor slides: it is laid out whole from the first
  frame, so a button on it is where it will be as soon as it is seen.
- **The edge does not run past its place**, so nothing below is pushed further than it will stand.
- **While it folds away it takes no tap**, and when it is folded it is not built at all.
- **One that is open when it is first seen** (a list scrolled back to a row left open) is simply there.
- **Its arrow turns**: down while it is away, up as it comes out (`FoldArrow`). An arrow first seen with its
  row already open points up from the start.

`Unfold` and `FoldArrow` are in `lib/screens/fold_away.dart`, beside `FoldAway`, the sheet of an order's
details that lies over the screen (`order-details.md`). The difference between the two is whether anything
is pushed: `FoldAway` lies over what is under it and pushes nothing; `Unfold` is in a list, and the tap
asked for the room it takes.

The categories of the menu's costs open to a list that can be hundreds of lines, built as it is scrolled:
their arrow turns, and the lines are there at once.

The settings of whichever field is picked inside a row of columns open under that row. Once none is picked
there is nothing to build them of, so they fold away as they were with the last field's name still on them
(`UnfoldLast`, beside `Unfold`). Another field picked while they are out is the same room with other
settings in it: nothing folds for that.

## What was tapped stays under the finger

Where one row is open at a time (the print layout editor), a tap on a row folds whatever is open above it
as the tapped row's own settings come out. The rows between would go up with that edge, the tapped one
among them: away from the finger, and off the top of the screen where what folds is tall.

So **the list is scrolled back by what folds above the tap, in the same frames**. The tapped row stands
where it was touched; what is above it comes down instead, and what the tap asked for opens under the
finger.

- **Only for a fold the tap asked for.** `Unfold` knows where a finger was lifted for the one frame that
  follows, which is the frame the fold begins in. A row folded later by anything else moves no list.
- **Only what folds above the tap.** A row's own settings, and anything under the finger, fold as they
  did.
- **At the top of a list there is nothing to scroll back.** The row goes up by as much as the list is
  short of it: it stands still for the first of the fold and goes up for the rest, never back down.
- **Settings in settings go as one.** Where a row's settings fold while the settings of a field in them are
  asked to fold too, those go away with the row's, whole: one edge moves, and what the list goes back by is
  what the row's settings stood. If the row is asked for again before it is gone, what was put away in it
  is away.
- **A row that is put elsewhere in its list as it folds moves no list.** A field moved out of its box in the print
  layout editor stands before that box as a row of its own, and a row that is added under another puts the ones below
  it one further down. Flutter has no place for such a row until the list is laid out anew, and throws when it is asked
  for one: the page broke (until 1 January 2027). Nor does one that is only kept, out of sight, for the cursor in it.
- **The list is told once it is over**, so the bar at the top is no longer tinted over a list that now
  stands at its top.
- **A device set to reduce motion** has the fold gone at once and the tapped row where it was, in the next
  frame.

It is in `Unfold` itself (`lib/screens/fold_away.dart`), so every list that opens rows has it and none
asks for it. Today only the print layout editor folds a row above the one tapped. The guests, the sales by
server, the dishes sold and the print log leave a row open until it is tapped again, so a tap there folds
nothing above it and they are as they were. A new list that keeps one row open at a time has this from
the start.

## The window under a kitchen screen's name

The window that changes a kitchen screen's stations comes out from under the screen's name, top down, and
goes back up into it; what it dims fades with it. Its buttons are where they will be from the first frame,
and no ticket under it moves (`kitchen-screens.md`). `Coming` and `ComingEdge` in `fold_away.dart` hand the
move down to the window.

## A dish lands on the check

A dish rung at this screen makes two counts give one small jump: the count on the dish's own tile, and on a
phone the count on the **Check** tab, where the check is out of sight behind the menu. They grow a third
and spring back in under a third of a second, drawn larger and not laid out larger, so nothing beside them
moves. On a tablet the check is beside the menu, and the line that was added is lit and scrolled to, as it
was before.

**It is the tap's, not the count's.** A count that goes up because somebody rang the same dish at another
terminal stands still, as everything does that nobody at this screen asked for. A count first shown more
than a second after the tap (a tile scrolled to later) stands still as well.

`Arrival` and `Landed` are in `lib/screens/landed.dart`. The menu makes an `Arrival` when a dish is chosen
(`menu/state.dart`), the order screen when it adds a line (`order/lines.dart`).

**The second is counted from the first frame drawn after the tap**, not from the frame the tap fell in. A
screen that stands still draws no frames, so at a menu nobody touched for a while, or on a kitchen screen
between two tickets, the last frame may be minutes old, and a quick tap is over before the next one is
drawn. Counted from that old frame every such tap would be stale and nothing would move for it
(`Arrival.takes`; found in round 7, and it held for the count's jump of round 5 as well).

## A kitchen screen answers the tap

A kitchen screen is worked, with a finger on its way to a dish all evening, so nothing on it moves by
itself: a ticket that comes in is simply there, and its news is a mark, the colour of its minutes in its
first minute (`kitchen-screens.md`). What moves on it answers a tap at that screen, and says where
something went:

- **The tick of a dish just tapped** gives the count's small jump, under the finger. A tick another screen
  set stands still, and so does the ring of a dish whose mark was taken back.
- **The tickets close up.** Done takes a ticket away, and the ones left glide to the places they now have,
  in about a third of a second. The eye follows each one to where it went; a screen that is simply another
  one has to be read again from its top. **Only the picture glides.** Every ticket is laid out in its new
  place from the first frame, so a tap during the glide marks the ticket that stands under the finger, as
  it did when there was no glide, and nothing is measured twice. A second Done during a glide takes each
  ticket on from where it is drawn at that moment.
- **Recall gives the small jump** when a tap finished a ticket: that is where the ticket went, and where to
  find it again.
- **Everything made.** When a tap finished the last ticket, the green mark over "Nothing to make right
  now." springs in (`one-look.md`, "A moment for what was done"). A screen that comes up empty, or that the
  hub emptied, has the mark standing still.

What the hub brings moves nothing: a ticket another screen finished is gone and the others are in their
places at once, also when it happens a moment after a tap here that moved no ticket. A tap is answered by
the one picture that shows its mark, and by none after it.

`ClosingUp` and `RenderClosingUp` are in `lib/screens/landed.dart`, beside `Arrival` and `Landed`. The
screen makes the `Arrival` in `_mark` and hands it on in `_draw` (`lib/screens/kitchen_screen.dart`).
`Arrival.takes` says once, to each thing that asks, that the tap is its to answer.

## A length grows in once

What is shown as a length (the tint on a row of All day, a bar of a chart) grows from nothing to its
length as the list or the screen it is on opens, in half a second, and never runs past its place: a bar
that overshoots says a figure that is not so. The open was asked for, and lengths that grow together are
read as measures of one thing.

**It is the open's, not the figure's.** A length that is another one later, because the hub said so, is
simply that one. Nothing is laid out by it: a length is drawn in room it has from the start.

`GrowIn` goes around a list of lengths and each of them asks `GrowIn.of` how far they have grown;
`MeterFill` is the tint that fills a row from its front by a share, and `MeterBar` the bar of a chart
(`lib/screens/grow_in.dart`). All day on a kitchen screen was the first use. A report's page
(`ReportPage`, `reports-look.md`) is a `GrowIn` too, and the list of Dishes sold another, so the bars of
every report grow in as it opens: by day and by hour, of the kitchen's times, under each dish. The lists of
Contests and of the notes for the shift are each one as well: the tints on a board's rows, and on the band
that says how far a note is seen, grow in as the screen opens. A board a manager asks for later ("Show the
board") is simply there.

Other days of a report, or the round arrow, were asked for with a tap: the report is read and opens anew,
and its bars grow in again. **Today, which reads again by itself, keeps its page**: its bars grew in when
it opened and are simply other lengths at each reading, its own or one asked for (`today_test.dart`).

## What comes to a screen that is watched

The owner asked for the guest display to be modernised (2026-12-04), and his rule is that nothing moves by
itself. The two meet here, and this is where the line is drawn.

**The guest display and the pickup board are watched, not worked.** Nobody's finger is on its way to
anything on them, and everything they show comes by itself: that is what they are for. So what has just
come to one of them may say so, where on a screen somebody works at it would stand still:

- **A dish the cashier just rang** rises a few points as it fades in on the guest display, and stands lit
  for a moment with the light a dish just rung has on the check. The guest's eye goes to what they just
  asked for. A dish whose count went up is lit again where it stands.
- **The total rolls** to what it is now: the old figure goes up and out as the new one comes up from under
  it, in a quarter of a second. A total that is simply another one the next time the eye passes says
  nothing; one that rolls says the dish was added to it.
- **An order paid before the guest's eyes**: the card the total stands on turns to the green of what is
  paid, and the tick springs in.
- **An order that turns ready** rises onto the Ready list of the pickup board in a ring of light.
- **One picture makes way for the next** (the welcome, an order, the thank you) with a short fade, as
  before, now a little larger as it comes.

What holds them:

- **It takes no room and pushes nothing.** A dish's line is where it will stand from the first frame; the
  dish is drawn a little lower in it, then in its place. The ring is drawn around a tile, not laid out
  around it. Nothing beside what came moves for the move.
- **Only what is news moves.** The dishes an order comes up with stand still, and so does the pickup
  board's first picture, and a tick on an order that was paid before it came to the screen.
- **It is over in a second and a half**, the rise in the first third of a second.
- **It is not for a screen somebody works at.** A new ticket on a kitchen screen, an order on the list of
  checks, a text that arrives: those stand still, and their news is a mark on a button
  (`nothing-shifts.md`). A new use of these pieces on a worked screen is a breach of that rule.
- **A device set to reduce motion gets none of it**: the dish is there, the figure is the new one.

`lib/screens/moment.dart` has the three pieces: `Fresh` (what has just come: `fresh` as it is first built,
`mark` for what it says that can change, `ring` for something with a ground of its own), `Rolling` (a
figure) and `ShapeBadge` (`one-look.md`, "A moment for what was done"). The guest display counts which
dishes are new in `_fetch` (`_freshFrom`, and `_watched`: the order was on the screen at the read before);
the pickup board in `_draw` (`_came`).

## A pane comes up over its list on a phone

On a phone a conversation comes up over the list of texts, what is picked in the menu editor over the
editor's list, and the paper of the print layout editor over its rows: `ComesOver`
(`lib/screens/comes_over.dart`). It rises a little as it fades in, in the time a
pushed screen takes, and goes back down faster. A tap on a row asked for it, or Back. The list is kept
under it, scrolled where it was, and is not drawn or touched while it is covered.

## A menu just saved

The tap on Save is answered where it was made: the button turns to the green of what is done and the mark
of it springs in once, in under half a second (`ShapeBadge`; `menu-editor-look.md`). Nothing else on the
screen moves for it, and the button is as wide as it was.

## A paper comes out of its printer

In the print layout editor the paper lies under a printer's slot, a dark bar across its top edge. As the
screen opens the paper comes down out of the slot once, its cut edge first, in the time of the app's slow
moves, and stands (`PaperFeed`, `lib/screens/paper_feed.dart`; `print-layouts-look.md`).

The paper of a print that is opened in the print log comes out the same way, once the hub has given it:
the tap on the print asked for it. It comes out again only if the print came out at another printer since,
which is another paper.

- **It comes out again when another paper is asked for**: another kind, another layout, the other width,
  another sample order. A tap asked for each. It says that what is shown now is another paper.
- **It does not for a change to the layout it shows**, however many there are: that is the same paper, and
  what is on it changes where it lies.
- **It is drawn coming, not laid out coming.** Its box is the whole paper's from the first frame, so
  nothing around it moves and a tap finds the paper where it stands. What is still in the printer is cut
  off at the slot; the paper's shadow at its sides is not.
- **A paper shorter than the travel** (a bag label) comes its own height.

## What makes way for something else

The map of the tables and the list of checks, one kind of check and another, an open category and the next,
what the menu editor has open: what was there fades out as what was asked for fades in over it, in about a
fifth of a second.

**A second tap inside that fifth of a second brings back what is still going.** It takes the place of what
was fading out, so there is one of each at every moment (`oneOfEach`, `lib/screens/one_of_each.dart`, which
every switcher that fades by itself is laid out with). The toolkit's own layout showed it twice, once going
and once coming, and does not allow that: until 2026-12-27 a quick double tap on the button between the map
and the list ended in "Duplicate keys found" in the app a developer runs. The app as it is built for the
restaurant does not look for that, and went on.

## What is pressed

A row or a tile gives a little under the finger (`PressableScale`, `theme.dart`). On a device set to reduce
motion it keeps its size; the ink under the finger still says it was touched.

## A device set to reduce motion

Every move on this page asks `MediaQuery.disableAnimationsOf(context)`: the screen is there at once, the
row is open at once, the count stands still.

## What is not done

- **A row that opens above the one that was tapped** (nothing in the app does so today) would push the
  tapped row down: only a fold is made up for, since how tall a row will stand is not known before it is
  laid out.
- **Boxes that come up over the screen** (dialogs) and **sheets from the bottom edge** come as they did.

## What is tested

`apps/pos_app/test/motion_test.dart`: a screen's edges from a row to the screen and back, frame by frame,
with the list under it measured still; a small button as an opener; a row that is gone; a second screen;
the keyboard; a touch on nothing, and a touch too long ago; the real list of checks and a real check. `Unfold` by itself and under a
server's figures in the sales report: the next line only ever goes down as it opens, never further than it
will stand, and what is on it is measured where it will be in every frame. The arrow. A count's jump by
itself, on the menu's tile (and not on the tile beside it, and not for a count that changed with no tap),
and on the Check tab of a real order on a phone; a tap on a screen that drew nothing for most of a minute,
which is as fresh as any other, and one nobody answered in its first frame. Each of them on a device set
to reduce motion.
`held_under_finger_test.dart` holds the tapped row: where it stands in every frame while a row above it
folds, in a list built whole and in one built as it is scrolled, at the top of a list and a little under
it, a fold under the tap and a fold nobody tapped for, settings in settings, and a device set to reduce
motion; `print_layouts_look_test.dart` holds it in the editor itself.
`UnfoldLast` by itself: the edge coming down, another thing picked with nothing folding, and the fold with
what was picked last still on it. `paper_feed_test.dart` holds the paper and its slot, and
`print_layouts_look_test.dart` when the editor's paper comes out and when it does not, its rows unfolding,
and the paper over the editor on a phone.
`kitchen_stations_test.dart` measures the window's edge coming down and going back with its buttons and
the tickets still. `grow_in_test.dart` holds the lengths that grow in, the tint and the bar, and
`report_cards_test.dart` that a report's page grows its bars once.

`switched_twice_test.dart` taps the button between the map and the list six times before either has come up,
and a kind of check nobody has likewise; it also reads that every switcher in `lib/` which fades by itself
shows one of each.

`apps/pos_app/test/closing_up_test.dart` holds the columns of a kitchen screen by themselves: where each
card stands, the glide after a tap frame by frame (drawn where it stood, laid out where it stands, a tap
mid-way reaching what stands there), a card that leaves or comes by itself, a tap of a moment ago, a tap
that moved nothing, a second tap during a glide, a narrower screen. `kitchen_screen_test.dart` ("the look,
and what moves for a tap") holds them on the screen: Done and the glide, a ticket the hub takes away, the
tick's jump and the tick another screen set, Recall's jump, the same on a screen that stood still for most
of a minute before the tap, the mark of everything made on a screen a tap
emptied, one that came up empty and one the hub emptied, a new ticket's mark with every other ticket
measured still, and a ticket's size as its minutes gain a figure. `grow_in_test.dart` holds a length that
grows in once, never past its place, with what stands on it measured still. Each on a device set to reduce
motion.

`apps/pos_app/test/menu_editor_look_test.dart` ("on a phone", "a menu just saved") holds the editor coming
up over its list and the mark of a save, each also on a device set to reduce motion; `texts_look_test.dart`
the conversation over the list of texts.

`apps/pos_app/test/moment_test.dart` holds the three pieces of a watched screen by themselves: a badge that
springs in drawn smaller and never laid out smaller; something fresh in its own room from the first frame
to the last, with the line under it measured still, lit again when its mark changes, with a ring where it
is told one; a figure that rolls, as wide as the figure it shows now. Each on a device set to reduce
motion. `guest_display_test.dart` ("what comes while the guest reads along") and `pickup_board_test.dart`
hold them on the two screens: only a dish rung now rises, a row that moved up a place is not lit, the tick
springs only for an order paid while it was on the screen, the board's first picture stands still.
