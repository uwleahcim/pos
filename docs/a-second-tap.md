# A second tap

The owner, 2026-12-24: "making everything work seamlessly with out hiccups, pauses, and breaks." And on
2026-12-08, of tables tapped again while the hub was slow: "it results in opening multiple checks for the table"
([one-tap-one-check.md](one-tap-one-check.md)).

People tap twice. A mouse is double-clicked out of habit, a finger is not sure that it was felt, and a hub that takes
a second leaves the screen as it was, so the button is pressed again. All of them mean one thing, once.

On 2026-12-28 every button of every screen and box was tapped twice in a row, 0.12 seconds apart, and what came of it
was held against one tap. What a second tap did:

| Tapped twice | What happened |
| --- | --- |
| **Done** on a kitchen ticket | the next ticket moved up under the finger, and was marked done too |
| **Delivered**, **Came back** | the next delivery was moved along too |
| the small arrow beside **Fire** | its menu came up under the finger, and the second tap sent the next course to the kitchen |
| **Save** or **Cancel** in a box under Location | the box shut, and the row behind it opened its own |
| **Close** on a check that is paid | it closed, and the button that took the place of Close opened its own page |
| the bin of a row: a choice, a size, a place or an option group of a dish, a menu's hours, a break of a shift, a slow time for points, a picture that goes with a text | the next row moved up under the finger, and was thrown away too |
| 48 buttons that open a box, a sheet or a menu | it came up and was shut again in the same breath: the second tap landed beside it |
| a dish ticked off in the kitchen, an allergy, a switch, a category of the menu | on, and off again: as if nobody had touched it |

And pressed again on a hub that takes a second:

| Pressed again | What happened |
| --- | --- |
| **Send** on a to-go order | it was sent twice, and the home screen was closed along with the order: a black screen |
| **Pay & send** | the box that takes the money came up twice |
| **Close** with money owed | "How was it paid?" came up twice |
| **Discount**, a comp, a void, **Reopen**, a gratuity taken off, the bill's printer, what goes in the bag, the table of a reservation, a shift written in, the menu's history | the box came up twice, one over the other |

The next day every one of them was tapped twice once more, on 266 screens and boxes: 1,727 places as on an iPad, 1,395
as on a phone. Two kinds more came to light:

| Tapped twice | What happened |
| --- | --- |
| **Put back** on a reservation that had ended | it goes gray until the hub has answered, and the second tap went on to the row behind it, whose page came up over the list |
| **Hold** on a call, **Mute** | held, and not held any more: the caller heard every word |
| what is picked: **Cooking** or **Ready** over the list of checks, a dish to split a check, a choice of a dish, a word like **Extra**, the days of a price, a section of the settings | picked, and not picked any more |
| a dish on the menu that asks for its size first | its sizes came out under the menu, and went away again |
| what a button shows or puts away: a key, a PIN, the search of the print log, the open checks of Today, the time clock at the sign-in; and a recording that is played | shown, and gone again |
| the arrow back, where a page has more than one level on a phone: a conversation, a dish in the menu editor, the search of the settings | back to the list, and then out of the page |

## What happens now

**What only just came up under the finger takes no tap** for its first 0.3 seconds. Nobody can have seen it yet. That
goes for a box, a page, a ticket or a row that moved up, and a button that took another's place.

**No box, sheet or menu is shut by a touch beside it** in its first 0.3 seconds, wherever that touch lands. Nobody
opens a box to shut it in the same breath.

**What is either on or off, open or shut, picked or not, takes one tap at a time.** Two taps within 0.3 seconds turn it
once. So does a button that becomes the other one of two as it is pressed: **Hold** and **Resume**, **Play** and
**Pause**, **Expand all** and **Collapse all**.

**The arrow back is one step back.** Two taps within 0.3 seconds lead from a conversation to the list of the texts, and
not out of them.

**Everything else takes every tap, however fast.** Two taps on a dish are two of the dish, two on a choice of which
there can be more (shrimp, chopsticks) are two of it, a number typed twice is there twice, and the key beside the first
one is another key. What the finger went elsewhere for is not held up either, and neither is anything that scrolls.

**A button that is gray takes its tap and does nothing.** On a row or a card that is tapped itself, that tap is not the
row's: not while the button waits for the hub, and not where there is nothing to do, like the arrow up of the first row
of a layout.

**A button that has to ask the hub something first is seen to once.** Until its box is up, and until what was said in
it is done, pressing it again does nothing.

**And it does not wait long.** What this device read before is what the box is drawn with where the hub takes more
than 0.15 seconds ([taps-do-not-wait.md](taps-do-not-wait.md)).

**What opens first stands.** Where something else was opened while a box was still asking, that box does not come up
over it any more, and the next tap counts as before. Until 2026-12-29 the box of a dish came up over the question why
another one is voided, which had been tapped after it.

What this costs: a cook who clears tickets faster than one every 0.3 seconds, tapping in one place without looking, has
every other tap left out. The ticket that was not cleared is still there.

## For whoever changes a screen

- `SecondTouch` (`apps/pos_app/lib/screens/second_touch.dart`) stands once around the whole app, in `main.dart`, and
  nothing has to be done for it. It sees that a place holds something else than before by what listens for a finger
  there: a button that turns into another one **in the same element** is the same listener. Where two buttons take
  turns in one place, each has a key of its own. So has a row that can be thrown away, or its bin: a key that says
  which one it is (its id, `ObjectKey(row)`), and where the rows are known by their place only, how many there are. A
  bin whose key is its place (`remove:$i`) is the bin of the next row as soon as this one is gone.
- What a control the app draws itself is, on or off, open or shut, picked or not, is said in its `Semantics`
  (`checked`, `toggled`, `expanded`, `selected`), to a screen reader and to `SecondTouch` alike. A row that opens says
  it with its `FoldArrow`; a chip, a segmented button and an icon button with `isSelected` say it by themselves.
  `selected` counts where the first tap turned it, because Flutter says it of every row of a list.
- A tooltip listens for a finger too, one that stays, and inside a chip it is a hair smaller than the chip.
  `SecondTouch` passes over it: what is tapped is the button it speaks of. Until 1 January 2027 a chip with a `tooltip`
  (**Mine** on the floor, **Problems** in the print log) was turned and turned back.
- Where a second tap means one more, nothing says `selected`: a `ChoiceTile` that `counts`. Every other one stands in
  `Turns`, for what a dish comes with is lit as "Medium" and as "No Medium" alike: that it is picked tells nobody that
  it was turned. Until 1 January 2027 two taps left it off and put it back.
- The arrow back in a page's bar is the same element before its press and after it, also where a `PopScope` turns the
  press into something else (the list again, the search closed). The theme draws it as an `ArrowBack`
  (`lib/screens/second_touch.dart`), which takes one tap at a time, so a page needs nothing for it. A way back that a
  page draws itself has to go with what it leads back from, as **All dishes** and **Back** on a kitchen screen do.
- A button that says by its name only what the next tap does (**Hold**, then **Resume**) stands in `Turns`
  (`lib/screens/second_touch.dart`).
- `test/turns_test.dart` goes through the code for whatever a tap turns, and fails for one that does not say so. What is
  right without it stands there in a table, with the reason.
- Whoever only asks what stands in a place, and touches nothing, asks `SecondTouch.standsAt`, never Flutter's own
  `hitTestInView`: that question would be taken for the second touch. `TapTakesFocus` asked it as a finger went up, was
  told that nothing is there, and a phone's keyboard stayed up over the category that had just been opened.
- A tap that awaits a hub's answer **before** it opens a box, or before it closes its screen, goes through a `OneTap`
  (`lib/screens/one_tap.dart`): `Future<void> _discount() => _oneTap('discount', () async { … });`. The name is what
  may not be done twice at a time. A tap that changes something at once (one more of a dish) does not: every one of
  those counts.
- And right before it opens the box it looks whether its screen is still the one in front:
  `if (!mounted || !inFront(context)) return;` (`lib/screens/close_box.dart`).
- What such a tap reads is read with `soon` (`PosTransport._repeated`), so that the box comes at the latest after
  `PosTransport.tapPatience`. Never on a page that keeps what it shows, or saves it back.
- What opens a **check** goes through `_oneTap` of the home screen, which also shows which table was tapped
  ([one-tap-one-check.md](one-tap-one-check.md)).
- A button that can be gray, on a row or a card that is tapped itself, stands in `KeepsItsTaps`
  (`lib/screens/keeps_its_taps.dart`): Flutter hands the tap on a gray button on to what it lies on. A `RowWithButton`
  does it by itself. Or the row takes no tap for as long as its button is gray, as the cards of the waitlist and the
  reservations do. Every page and box that a test draws is looked over for one that hands it on
  (`test/gray_buttons.dart`).

## Looked at and left

- **A held Enter key** repeats, and a box that comes up takes the next one. No button that sends money or food to
  somebody is the first of its box; not changed.
- **What is sent twice with the same value** (a preference, a dish sold out, a printer's test page) comes to the same,
  or to one more piece of paper.

## Tests

`apps/pos_app/test/second_touch_test.dart` has the rule on small screens of its own, and
`apps/pos_app/test/second_touch_screens_test.dart` the real ones: the kitchen, the deliveries, a check, every list with
a bin at its rows, everything that is picked or shown and put away again, and the whole app as `main.dart` puts it
together. `apps/pos_app/test/turns_test.dart` looks for the next one in the code.
`apps/pos_app/test/close_check_test.dart` has Close.
`apps/pos_app/test/one_tap_test.dart` has every button that asks before its box comes up, pressed twice on a slow hub,
and once on a slow hub by somebody who used it before. `apps/pos_app/test/close_box_test.dart` reads `lib/` for a box
that asks and does not look whether it is still in front, and `repeat_taps_test.dart` has one that came late.
