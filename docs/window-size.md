# A window that changes size, and a mouse with a wheel

The owner, 2026-12-04, with three pictures of Settings: "The setting has a bug where the vertical alignment
is center when content doesn't fill the screen. Also, anything that can scroll with touch should also work
with mouse scroll wheel if the cursor is over scrollable content. The settings page doesn't automatically
scale when the window size is changed on macOS. This also applies to most other pages (some pages work
correctly like location)."

A tablet has one size and a finger. A Mac has a window that is dragged larger and smaller while a screen is
open, and a mouse. This page says what the app does for those two, and where the code is. How a screen is
laid out for the room it has is not here (`how-much-fits.md`); the owner's rule for it is that a screen is
laid out again for its room and never zoomed.

## A settings page starts under its bar

Settings, Location and Reports stand in one frame (`SettingsTwoPane`, `lib/screens/settings_pane.dart`): a
rail of sections beside the page on a wide window, a row of chips over it on a narrow one.

- **The page is as tall as the room it is given, whatever is on it.** With one section picked, a page of two
  boxes starts right under the chips, and the chips are where they were with every section showing. Before,
  the frame was as tall as what it held and stood in the middle of the screen: picking a section moved the
  chips down the screen, which `nothing-shifts.md` forbids.
- The page's list fills the frame (`fit: StackFit.expand` in `screens/settings/view.dart`), so the ground under a
  short page is the list's own: a finger dragged there, or a wheel turned there, is the list's.

- **The page is the same one beside the rail and without it.** A search takes the rail away, and so does a window
  made narrow: the page stands under a key of its own (`_page`), so it keeps where it was scrolled to and what was
  typed on it.

A new page in this frame hands it something that scrolls; the frame gives it the height.

## A screen follows its window

Every screen the app pushes comes out of what was touched (`motion.md`), drawn by `PosPageRoute`
(`lib/screens/theme.dart`). The route used to keep the size the screen had when it opened: a window made
larger afterwards left the screen at its old size in a corner, and one made smaller cut it off. That was
"most pages". Location opens after a box for the manager's PIN, with nothing touched for it, and so took
the other way in, which had no size to keep: that is why it was right.

- **The route reads its room as it is laid out** (a `LayoutBuilder`), never a size it remembers. A screen
  that is open is exactly as large as its window at every moment, and lays itself out again for the new
  size, as it would have had it opened at that size: side by side from 720 or 840 wide, in a column under
  that.
- **Nothing is zoomed.** The words are the size they were; more of them show.

### What a screen keeps when its layout changes

A screen that goes from one layout to another as its window crosses a width keeps what was being done on
it. Every main screen was put through four sizes, each to each (a phone's, a small window, a tablet's, a
large window), about 150 times in all, and compared with the same screen opened fresh at that size. One
lost something, and no longer does:

- **A check and its menu** stand side by side from 720 wide and are two tabs under that. The menu was made
  anew on the way across, so the category that was open closed. The check and the menu now each keep their
  state across it (`_checkKey`, `_menuKey` in `lib/screens/order/view.dart`).

Known and left: under 720 the check opens on its Menu tab, so a window dragged narrow and wide and narrow
again shows the Menu tab, whichever tab was showing before. The menu behind More on the home screen keeps
the form it opened in until it is closed.

The window has no least size (`macos/Runner/MainFlutterWindow.swift`). Every screen is laid out down to a
phone's width; a window dragged narrower than that is not looked after.

## A phone's camera

A phone held sideways has its camera at one side and round corners at both, and says how much of each side
that takes: 59 of an iPhone 16's 852. What is drawn there is cut into.

- **Every screen stands between the two strips** and is laid out for the width it has there, 734
  (`BetweenTheSides`, `lib/screens/between_the_sides.dart`, which `PosPageRoute` puts around every screen
  and `main.dart` around the first). The strips are the screen's own ground, so a box or a sheet that comes
  up over the screen dims them with it.
- **A phone that is turned keeps what is open on its screen.** It is the same screen, laid out again.
- **A sheet from the bottom edge says `useSafeArea: true`** and keeps clear of the strips, and of the clock
  at the top, by itself (`how-much-fits.md`).
- Upright, on a tablet and on a Mac nothing is taken at the sides, and nothing is different.

Until 2026-12-27 only the bar at the top kept clear. A check's headings and its total ran under the camera.
The rows of the check do keep clear by themselves, and did so inside a column that has no room for it: a
dish was named with a letter or two to the line. No test had a phone with a camera until then;
`test/phone_on_its_side_test.dart` has.

## The mouse's wheel

Whatever a finger scrolls up and down, the wheel already moved while the mouse was over it. Two places it
did nothing, and now does. Both are the app's own way of scrolling (`PosScrollBehavior`,
`lib/screens/wheel.dart`, handed to the app once in `main.dart`): no screen asks for either.

### A row that runs sideways

The chips over the settings, the rooms over the floor map, the seats and courses over a check, the days of
the book: a finger swipes them, and a wheel only turns up and down.

- **The wheel moves such a row while the mouse is over it**, a notch of the wheel as far sideways as it
  would have gone down.
- **A list the row stands in goes first.** Where the row is part of a page that can itself still move the
  way the wheel turns, the page moves, as it always did: a page scrolled past a row is not caught by it.
  Once the page is at its end, the wheel moves the row.
- Shift and the wheel, and two fingers sideways on a trackpad, moved these rows before and still do.
- **Not a text box** (a long line in one is moved with the cursor), and **not pages turned one at a time**
  (a calendar's months, the Check and Menu tabs on a phone): a notch would leave one between two pages and
  it would spring back.

### Beside a page's list

On a wide window a page's list is a column in the middle, or stands beside a rail, and the rest is empty
ground. The mouse rests there, and the wheel did nothing until it was moved over the column.

- **The wheel moves the page's list from anywhere level with it** (`WheelBesideAList`, which `PosPageRoute`
  puts around every screen and `main.dart` around the first).
- **Only on a page with one list.** With two (a check beside the menu, the dishes beside one dish's page)
  the wheel moves the one the mouse is over and no other.
- **Only level with the list.** Over the top bar, or a bar at the bottom, nothing moves.
- **Only over nothing that scrolls itself.** Over a row of chips the wheel is the row's; over a list that
  has reached its end it does nothing more.
- Under a box (a dialog) the page stays.

### Something that takes the wheel itself

The floor map and the floor editor's plan grow and shrink with the wheel. Each stands in a `TakesTheWheel`,
which tells the page that the wheel was theirs, so no list beside them moves. **Something new that listens
for the wheel (`onPointerSignal`), or an `InteractiveViewer`, stands in one.**

### Not done

- A list is not dragged with the mouse's button held, as a finger drags it. Flutter leaves that out for a
  mouse on purpose (a drag selects words and moves things), and the wheel, the bar at the list's edge and
  the keyboard move it.
- Two fingers on a trackpad over empty ground beside a list move nothing; over the list they do.

## For the next change

- A screen is pushed with `PosPageRoute`, never a route of its own (`one_look_test.dart` holds it): that is
  what makes it follow the window and take the wheel beside its list.
- Nothing keeps a size from `MediaQuery` or a `LayoutBuilder` in a field to use later. It is read where it
  is used, in `build`.
- A layout that changes at a width, with something in both forms that has a state worth keeping (what is
  open, what is typed), gives that thing one `GlobalKey` in both.
- A test that pumps a screen under a plain `MaterialApp` has neither wheel rule. `app()` in
  `test/window_size_test.dart` is the app as `main.dart` makes it.

`test/window_size_test.dart` holds all of it: where a short settings page starts and that its chips do not
move, on a phone and in the frame alone; a screen opened from a button at one size and measured after the
window was made smaller and larger, and on its way back into its button; the open category across 720; the wheel over a
sideways row alone, in a list that can move and one that cannot, with Shift, in a text box, over pages;
and the wheel beside one list, beside two, over the bar, over a map, and under a box.
