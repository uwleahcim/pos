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

## What is tested

`apps/pos_app/test/nothing_shifts_test.dart` holds the rule as positions that must not change: the sign-in
pad through digits, a wrong PIN and the camera's words; a PIN box before, with and after "Wrong PIN"; the
home screen, the floor map, a check, a list and the kitchen screen as the hub goes and comes back; and the
bar's own line at every size of type. `today_test.dart`, `catering_test.dart` and `texts_test.dart` hold it
for their screens. A new screen that can fall behind the hub says so with `BarTitle` and adds its case.

## Not done yet

These still take room when they come, and give it back when they go. Each needs a new home that was not
obvious enough to pick without the owner, so they are listed instead of guessed at:

- **The home screen's two lines**: "Kitchen is busy: new quotes +15 min", and the alarm for online orders
  waiting. Both are lines to tap, and both come because of somebody else's doing.
- **The lines over a check**: allergies, food ready to carry, the guest's note and tags, calls and texts
  from this customer, the website's order, and when a to-go order is for. Most are there from the moment
  the check opens, but "food ready", a call and a text arrive while it is open.
- **Deliveries**: the line that says Shipday is in trouble. **Texts**: the lines that say Twilio is.
- **The to-go details**: the customer's card and the booked-tables card that appear once a number is typed.
- **Dialogs**: the line that says a save failed, in some thirty of them. It answers the person's own tap on
  Save, which is why it was left; reserving a line in each is mechanical work.
- **A refusal longer than one line** in a PIN box on a small phone set to large type: it wraps, and the box
  grows by that line.

Things that open because the person tapped them (a section, the seating bar on the floor, the time clock's
note at sign-in) are within the rule and stay.
