# Nothing shifts by itself

The owner's rule, 2026-11-30, in his words:

> Don't have elements in the UI that pop out of no where or disappear that causes whole parts of the UI to
> shift. In the login screen, "enter your pin" disappears after inputing the first pin, which causes
> elements of the UI to shift. When the pos app cannot connect to the server/hub, a red banner pops up
> across the screen and shifts everything below it down.

A finger is on its way to a button when the hub drops out, a text arrives or the fourth digit is typed. If
the screen moves under it, the tap lands on something else. So:

**Nothing takes room, or gives it up, by itself.** "By itself" means for anything but what the person at
the screen just asked for: the connection, another screen's work, a timer, an answer that came back, or a
side effect of typing. A tap that asks for more (opening a section, adding a seat, picking Delivery and
getting the address boxes) may make room for it: that is the person's own doing, and they are looking at it.

## How a screen says something without moving

- **Trouble with the hub is said in the top bar**, which is always there. The bar turns the colour of
  trouble and one small line under its title says what it means for this screen
  (`lib/screens/bar_note.dart`: `awayBarColor`, `BarTitle`, `awayWords`). The title stays where it is; the
  line is drawn in the room the bar has under it, in fewer words where the bar is narrow, and nothing under
  the bar moves. A strip between the bar and the screen is what this replaced; do not add one.
- **While no backend answers and orders are only taken down** (ADR 6), the home screen and a check do the
  same through `WhileCapturing`, which rebuilds the bar alone, and only when that state changes. A check
  says "Nothing prints, cash only, prices are estimates" under its title. The home screen says it beside
  the Floor and Checks switch where a wide bar has room, under the name on a phone, and by its colour alone
  where neither fits. The red cloud in the same bar opens the whole card, as before.
- **A line that may appear under a box has its room from the start.** A box whose "Wrong PIN" or "From 0.01
  to 65.01" shows up as the person types gets `helperText: ' '` in its decoration (`PinPrompt` does this
  for every PIN box), so the box and the buttons under it are as tall before, with and after the words.
- **Words that change keep their place.** The sign-in pad's "Enter your PIN" stays while the PIN is typed;
  the dots under it say how far it is, each in a box that does not grow with its dot. The line under the
  camera's picture has room for two lines whatever it says. A line that only sometimes has something to say
  (the change due in the pay dialog) is drawn empty the rest of the time.
- **A screen that can no longer read** (Today, once the PIN's hour is over) says so in its bar as well,
  with the button to go on where the bar's own button was.
- **News that is not trouble with the hub stands on the button it belongs to**, as a mark over the
  button's own corner or in its colour. A mark takes no room on any size of screen, and a tap on it is a
  tap on the button that was there anyway. On the home screen (since December 2026; both were lines
  between the bar and the list before, and pushed every row down as they came):
  - **The kitchen is busy**: the **To go** button carries a tag over its corner, a flame and "+15 min"
    (`RushTag` in `lib/screens/rush.dart`). It is where whoever takes the next to-go order is about to
    tap. The rush is changed from **Kitchen rush** behind More, not from the tag.
  - **Online orders to look at**, for a manager: their number stands on the corner of the **Online
    orders** button, which is in a manager's bar all the time for that, and the button is red while no
    online order arrives (`HomeEntry.count`, `attention` and `trouble`; a button that `yields` is the
    first to be its icon alone, so it never costs the others their words). A phone's bar has no room for
    the button: there the words stand under the manager's name, in the room the bar always has under it
    (`HomeNotice`), and More carries its dot.
- **A bar holds the same buttons all night.** A button that came with the first party waiting and went
  with the last (the waitlist's, on a phone) moved the switch beside it each time: it is there all the
  time now, with its count on it. And the bar is the same from the moment somebody signs in: the home
  screen starts from the answers the last person at the screen had (`PosApi.quotesHeld`, `waitlistHeld`
  and their like) while it asks the hub again, so no button pops in beside the one a finger is on its
  way to. Only the first sign-in after the app was started has nothing to start from.

- **A check says food is ready in its top bar** (since December 2026; it was a green strip under the
  bar, which came when a cook ticked a dish and went when it was carried). The bar turns the green of a
  dish that is ready and names what waits under the check's name, through the same `BarTitle`: the
  names where they fit, "2 dishes ready" or "2 ready" where they do not. **Went out** stands at the end of
  the title's own room, just before the bar's buttons (`_WentOut`): it takes its width from the title,
  which gives up words for it (`_FitTitle`: "Table A7 · open", "Table A7", "A7"), so none of the bar's
  buttons moves; its words where there is room, a double tick alone on a phone. Trouble with the hub wins
  the bar while there is any.
- **A to-go order's texts and recorded calls share one line, and each has its place from the start**
  (`ContactStrip`, `lib/screens/contact_strip.dart`; they were two lines, and the calls' came a little
  after the call ended, often while the order was still being rung in). The calls' end of the line is as
  wide with no call as with many, and empty until there is one; where nobody may text, the line says "No
  recorded calls yet". A text that arrives changes the words of its half.
- **What a check reads as it opens comes up with the check, in one step**: the customer's note, tags and
  points, the calls and the texts with their number, and who the host seated at the table. They are asked
  for once the check is read and before it is drawn (`_linesWait` in `_fetch`: four tenths of a second at
  most, a hub slower than that is not waited for and its lines come when they do). What this screen sent
  meanwhile stays laid over the check: the outbox is told what the read shows only when it is drawn.
- **Words that may grow to a second line have two lines' room from the start**: a delivery's line under
  the bar, which a driver taking the order and Shipday's word make longer (`linesTall` beside `wordsWide`
  in `bar_note.dart`). Room is kept by measuring, not by drawing words nobody sees: a hidden copy would be
  found by the tests and read out by a screen reader.

## What is tested

`apps/pos_app/test/nothing_shifts_test.dart` holds the rule as positions that must not change: the sign-in
pad through digits, a wrong PIN and the camera's words; a PIN box before, with and after "Wrong PIN"; the
home screen, the floor map, a check, a list and the kitchen screen as the hub goes and comes back; the
home screen as the kitchen gets busy and online orders want a look, and in the first frame after the next
person signs in; a check as food gets ready and goes out, as a call is recorded and a text arrives, in the
first frame that shows it (on a hub that takes a moment, and on one too slow to wait for), and as a driver
takes its delivery; and the bar's own line at every size of type. `today_test.dart`, `catering_test.dart` and `texts_test.dart` hold it
for their screens. A new screen that can fall behind the hub says so with `BarTitle` and adds its case.

## Not done yet

These still take room when they come, and give it back when they go. Each needs a new home that was not
obvious enough to pick without the owner, so they are listed instead of guessed at:

- **On the home screen**: the **To go** button names the caller while a call is on the line and for a
  little after ("To go · 781 555 0142"), and grows to the left for it; on a phone the **Tab** button beside
  it gives up its word then. Over the floor map, the count of tables that need a look stands at the end of
  the rooms' row only while there is one (the rooms' names scroll under it; none of them moves).
- **On a check**, what is left after December 2026:
  - **The kitchen's word under a dish** ("ready 18:50", "went out 18:52") is a line of its own under that
    dish, and the dishes below it move down by it when a cook ticks. It wants a place on the dish's own
    row; which one is the owner's to pick.
  - **A line that somebody else's work adds while the check is open**: an allergy another terminal noted,
    a party the host seats on the table, a guest's number, a first call recorded with a table's check or
    a tab. Each is there from the first frame when it was already so as the check opened.
  - **An order that is only being opened** (To go, before anything is rung in) asks about its customer as
    the number is typed: their note, their card and the Text line come then, as a side effect of typing.
  - **A hub slower than four tenths of a second** to say what it knows of the customer: the check is
    drawn without those lines, and they come when it answers.
  - **The check's first frame itself**: the menu is drawn while the check is still being read, and the
    lines that stand over both come with the check a moment later, once.
- **Deliveries**: the line that says Shipday is in trouble. **Texts**: the lines that say Twilio is.
- **The to-go details**: the customer's card and the booked-tables card that appear once a number is typed.
- **Dialogs**: the line that says a save failed, in some thirty of them. It answers the person's own tap on
  Save, which is why it was left; reserving a line in each is mechanical work.
- **A refusal longer than one line** in a PIN box on a small phone set to large type: it wraps, and the box
  grows by that line.

Things that open because the person tapped them (a section, the seating bar on the floor, the time clock's
note at sign-in) are within the rule and stay.
