# Motion

The owner, 2026-12-04: "Animations should be used to help guide function." This page says what moves in
the app, what each move tells the person at the screen, and where the code for it is. The rules every move
is held to are in `nothing-shifts.md`, "Motion": somebody asked for it, it says where a thing came from or
where it went, it is short, and a device set to reduce motion gets none of it.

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
print's paper, the parties seated earlier, the reservations that are over, the deliveries finished today)
comes out from under its line, top down, and goes back up into it. The lines below go down and come up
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

## What is pressed

A row or a tile gives a little under the finger (`PressableScale`, `theme.dart`). On a device set to reduce
motion it keeps its size; the ink under the finger still says it was touched.

## A device set to reduce motion

Every move on this page asks `MediaQuery.disableAnimationsOf(context)`: the screen is there at once, the
row is open at once, the count stands still.

## What is not done

- **The print layout editor** keeps its own openers. It is a tool of its own, with dragging in it.
- **Boxes that come up over the screen** (dialogs) and **sheets from the bottom edge** come as they did.

## What is tested

`apps/pos_app/test/motion_test.dart`: a screen's edges from a row to the screen and back, frame by frame,
with the list under it measured still; a small button as an opener; a row that is gone; a second screen;
the keyboard; a touch on nothing, and a touch too long ago; the real list of checks and a real check. `Unfold` by itself and under a
server's figures in the sales report: the next line only ever goes down as it opens, never further than it
will stand, and what is on it is measured where it will be in every frame. The arrow. A count's jump by
itself, on the menu's tile (and not on the tile beside it, and not for a count that changed with no tap),
and on the Check tab of a real order on a phone. Each of them on a device set to reduce motion.
`kitchen_stations_test.dart` measures the window's edge coming down and going back with its buttons and
the tickets still.
