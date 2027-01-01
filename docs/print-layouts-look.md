# How the print layout editor looks

The owner, 2026-12-04, of the print layout editor and four other parts of the app: "Modernize them too to
be something that would shown at an Apple keynote or Google IO event. Implement the very best of Material
Design 3."

Until then the paper stood on the bare screen under a thin rule, a row's settings were there at once and
gone at once with one arrow swapped for another, a row had sharper corners while it was the one worked on,
and on a phone the editor and the paper were two screens under a pair of buttons with a tick on the picked
one: going to the paper and back threw away where the editor had been scrolled to.

What the editor edits did not change: no setting, no key, no route, nothing of the hub, and nothing of what
is printed. This is how the screen is laid out and how it answers, and nothing else. What the editor does
is held by its own tests (`apps/pos_app/test/print_layouts_test.dart`).

## The paper comes out of a printer

- **The paper lies in a tray**, a ground of its own that is darker than the screen, under the buttons that
  pick a sample order. The paper is the brightest thing on the screen by day and in the dark: it is what
  the screen is for.
- **A printer's slot lies across the paper's top edge**: a dark bar a little wider than the paper, with
  the paper's edge inside it. It is dark by day, and a grey that can be told from the ground in the dark.
- **The paper comes down out of the slot once as the screen opens**, its cut edge first, in under half a
  second, and then it stands.
- **It comes out again when another paper is asked for**: another kind (tickets, bills, pack sheets,
  labels), another layout of that kind, the other width of paper, another sample order, a real ticket
  picked for the preview, or one of its stations. A tap asked for each of those.
- **It does not come out again for a change to the layout.** A field switched off, a row moved, a size
  picked: the paper is the same paper, and what is on it changes where it lies, as fast as before. Nor
  when the hub's own drawing of the paper replaces the app's first sketch a moment after a change.
- **Opening the settings of a field that the sample on show does not have** picks a sample that has it,
  as before. That is another paper, so it comes out of the slot: the eye is told the paper changed.
- **It is drawn coming, not laid out coming.** The paper's place and size are its whole place and size
  from the first frame, so nothing around it moves, and a long paper scrolls as it did.
- **The tray runs from edge to edge of its pane**, with round corners at its top. The paper is exactly as
  wide as it was before it had a tray, on the smallest phone too: the tray takes no room from it.
- On a device set to reduce motion the paper stands from the start.

## A row's settings unfold under it

- **A row opens as every row of the app that opens in place does** (`motion.md`): its settings come out
  from under its line, top down, the rows below go down with their edge, and they go back the way they
  came. What is on them neither fades nor slides.
- **Its arrow is the app's one arrow**, which turns: down while the settings are away, up while they are
  out. The editor no longer swaps one arrow for another.
- **A row of columns** has the sign of settings at its end, lit in the theme's colour while they are out.
  Its columns are always out, so it has no arrow.
- **A field inside a column or a box** opens its settings under its row the same way. Another field of the
  same row picked while they are out is the same room with other settings in it, at once. Put away, they
  fold with the field's name still on them.
- **A layout's matching rules** ("Edit when used", "Hide when used" while they are out) unfold under the
  layout the same way. The button keeps the sign of settings whether they are out or not; its words say
  which. It stands under the layout's row and not beside its switch, where a small phone cut its words.
- **A row is of one roundness** whichever kind it is (a field, a row of columns, a box) and whether or not
  it is the one worked on. The ring of the row worked on is drawn on the row's own edge. What unfolds in a
  row is cut at its corners.

## On a phone

- **Edit and Preview are the app's buttons for one of two**, as the order screen has them for its menus
  (`ExpressiveButtonGroup`): the picked one is filled, neither has a tick, and they take the width of the
  phone. This was the last pair of buttons in the app with a tick on the picked one (`one-look.md`).
- **The paper comes up over the editor**, as a conversation does over the list of texts, and goes back
  down to it. The editor under it is kept as it was: back from the paper it is scrolled where it was, with
  the row that was open still open. It used to start again from the top.
- **The paper comes out of the slot as its pane comes up.**
- **What changes the shape of a row stands in its settings**, as buttons with their names: a column more, a row of its
  own again, out of its box, a box taken away. Beside the row's name stand the arrows, the switch and the arrow of its
  settings, and the name is whole. From 440 across they stand beside the name as signs, as they always did. Until
  2027-01-01 they did on a phone too, and left the name 30 of its width: a box was called "Bounding box · …", and a row
  of columns in it "3-…".
- **A name says as much as it has room for** (`_RowName`): "Bounding box · Double (===) (4)", "Bounding box (4)",
  "Box (4)". How the row is set stands under it the same way, and "Hidden" where the row is off.
- **What is moved out of its box or its row of columns stands over that from then on, its settings out, and the list
  goes there with it** (`_moveOut`), as it goes to a row that was just added. Until 2027-01-01 that button broke the
  page.

## Good to know

- **Nothing moves by itself.** The paper moves when a tap asked for another paper, a row's settings when a
  tap opened or shut them, the phone's pane when Edit or Preview was tapped.
- **Every move asks the device first**: set to reduce motion, the paper stands, the settings are there and
  gone at once, the pane is up at once.
- **The paper is still paper in the dark**: a picture of what the printer makes.

## The tapped row stays under the finger

When a row is opened while another row above it is open, that one folds as this one unfolds. The list is
scrolled back by what folds, in the same frames, so the row that was tapped stands where it was touched and
its settings open under the finger (`motion.md`, "What was tapped stays under the finger"). At the top of
the list, where there is nothing to scroll back, the row goes up as it did.

## Left as it was

- **The boxes that come up over the screen** (add an element, a new layout, pick a real ticket, a logo)
  and the menu at the top of the screen.
- **Dragging** a row, a column's edge, and the marks of where a dragged field would land.
- **The settings themselves**: their buttons, sliders and boxes, and the order they stand in.

## For developers

- `lib/screens/paper_feed.dart` (new): `PaperFeed({feed, child})`. `feed` is which paper was asked for,
  compared with `==`; the paper comes out once at first and again when `feed` is another one. The editor
  passes the kind, the layout's id, the paper's width, the sample, the real ticket's order and its station.
  A new way to ask for another paper is added to that record. `RenderPaperFed.raised` is how far above its
  place the paper is drawn; the tests read it.
- `lib/screens/fold_away.dart`: `UnfoldLast({child})` (new) is an `Unfold` of what may be gone when it
  folds. It keeps the child it had last and folds away with it. `Unfold` and `FoldArrow` are as they were.
- `lib/screens/print_layouts/` (the parts of `print_layouts_screen.dart`): `_previewPane` (`preview.dart`)
  holds the tray (`layout-paper-stage`) and the feed; the phone's body (`view.dart`) is an
  `ExpressiveButtonGroup` (`layout-mobile-view`) over a `ComesOver`; `_elementCard`, `_gridRowCard` and
  `_boxCard` (`element_card.dart`, `grid.dart`, `box.dart`) share `_rowRadius` (`state.dart`) and unfold
  with `Unfold`; the settings of a field inside a column or a box with `UnfoldLast`. What changes a row's shape is a
  `_Reshape`, drawn beside the name or in the settings, and the name a `_RowName` (`row_head.dart`).
- The keys of the editor are as they were. New ones: `layout-paper-stage`, `layout-mobile-view`,
  `paper-slot`.
- A row of the editor is laid out only near what shows: a test scrolls to a far row before it taps it.

## What is tested

`apps/pos_app/test/paper_feed_test.dart`: the paper drawn its travel higher at first and coming down frame
by frame with its box measured still; a short paper coming its own height; the cut at the slot, and none
once it stands; a tap finding the paper where it stands on its way; another paper feeding again and other
words on the same paper not; one asked for while the last is still coming; a device set to reduce motion;
the slot's place, size and colours by day and in the dark.

`apps/pos_app/test/print_layouts_look_test.dart`: the tray's ground and corners by day and in the dark and
its edges on a tablet and two phones; the paper's width on each, which is what it was; the paper coming
out as the screen opens, through the hub's answer; coming out again for a sample, a width, a kind and a
layout; standing through a field switched off, a row moved, a row opened and two settings changed; a
device set to reduce motion. A row unfolding and folding back, frame by frame; the same at once without
motion; no arrow of the editor's own and no tick, on a tablet and a phone; a row of columns' sign and its
settings; a field inside a column, another one picked, and the fold with its name still on it; the one
roundness of the three kinds of row and the ring; the matching rules' button. On a phone the two buttons
and their place; the paper over the editor, which is found scrolled where it was with its row open; a
small phone with large type running off no edge; and what changes a row's shape, in its settings there and beside its
name on a wide screen. A tap on an arrow that is gray, at the list's top or its foot, opens no settings.

`motion_test.dart` holds `UnfoldLast` by itself and the scan for an arrow of a screen's own, which now
allows none to the editor. `one_look_test.dart` scans for a ticked pair of buttons anywhere in `lib/`, and
that the editor's paper is fed by `PaperFeed` and comes over its editor with `ComesOver`. The editor's own
tests (`print_layouts_test.dart`) pass unchanged.
