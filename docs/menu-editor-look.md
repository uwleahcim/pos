# How the menu editor looks

The owner, 2026-12-04, of the menu editor and four other parts of the app: "Modernize them too to be
something that would shown at an Apple keynote or Google IO event. Implement the very best of Material
Design 3."

Until then the list was plain rows under a pair of buttons with a tick on the picked one, and what was open
was one long run of boxes of a fixed width under small headings with a thin rule between them, the same on
a phone and on a wide screen. The button that adds a dish floated over the editor's last boxes.

What the editor edits did not change: no box, no word under a box, no key, no route and nothing of the hub.
This is how it is laid out and how it answers, and nothing else.

## The list has rows of one make

- **A dish and an option group are cards**, as a conversation is in the list of texts: the name, and under
  it the dish's other name and its prices, or the group's options. A card gives a little under the finger.
- **The one that is open beside the list is lit**, on the theme's second colour, and is no larger for it.
- **A category's name stands over its dishes**, in capitals in the theme's colour, with the sign of
  settings at its end. A tap opens the category itself, and its name is lit while it is open.
- **The pages that stand ahead of the rows** (all the costs on one page and all the prices on one page,
  ahead of the dishes; what Extra, On the side and Light charge, ahead of the option groups) are rows of
  the same make with a sign at their front.
- **Dishes and Option groups are the app's buttons for one of several**, as the order screen has them for
  its menus (`ExpressiveButtonGroup`): the picked one is filled, and neither has a tick (`one-look.md`).
- **Search has a cross that clears it.** A search that finds nothing says so in the middle of the list:
  "No dish has that in its name."
- **The pencil of a change not saved yet has its room at the row's end from the start**, so a dish's words
  are no narrower once it is there (`nothing-shifts.md`).
- **A dish that is off sale** is struck through, as before.
- **The list is laid out as it comes into view.** A menu of several hundred dishes opens as fast as a short
  one. Each of the two lists keeps where it was scrolled to.
- **The button that adds a dish or an option group stands at the foot of the list it adds to**, never over
  the editor beside it. The list keeps room under its last row, so the last dish can be brought up clear
  of the button.

Beside an editor the list is 340 wide, with one thin rule between the two.

## What is open is a page of cards

What is open says its name large at the head of its page: the dish with **On sale** at its end, a category
as "Category: Appetizers", an option group with the dishes that ask for it in quieter words under it.

Each of its parts is on a card with its name at the top, the card and the heading a report has
(`reports-look.md`: `ReportCard`, `ReportHeading`). No rule stands between parts.

| Page | First column | Second column | Across the page, under them |
| --- | --- | --- | --- |
| A dish | its names and category; sizes and prices | prints at; on the menu; option groups; goes with | Delete this dish |
| A category | its names and station; on the menus | the option groups every dish in it asks for | |
| An option group | how many are picked, several of the same, where its options come from | on the tickets at; Extra, On the side, Light | its options |
| Extra, On the side, Light | what the words charge everywhere | | |

- **One column, 640 wide at most, in the middle of the room beside the list**: a phone, a tablet either way
  up, a Mac. In one column a dish reads in the order a dish is set up in: names, prints at, sizes and
  prices, on the menu, option groups, goes with.
- **Two columns where the room beside the list is 1,280 or more** (a wide desk screen). Each column then
  still has a size's boxes on one line.
- **The editor says which card stands in which column.** It is never worked out from how tall the cards
  are, so a size added to a dish moves no card to the other side (`nothing-shifts.md`).
- **An option group's page is two columns wide on a wide screen whatever is in its second column**: its
  options close the page across both, and an option's row is one line there.
- **Boxes end at the edge of their card.** Two to a line where each has 240 across, one to a line on a
  phone, every line stretched to the card's edge. A box with no neighbour (the kitchen's name, a station)
  is as wide as the one over it, not as the whole card. The three boxes of how many are picked stand on
  one line on a tablet and two to a line on a phone, where their names are read in full.
- **An option a dish comes with is a lit button, "Default"**, where it was a tick box (`one-look.md`).
- **With nothing picked** the room beside the list says "Pick a dish, a category or an option group." in
  its middle.

## On a phone

- **What is picked comes up over the list**, as a conversation does over the list of texts, and goes back
  down to it with "Back to the list". The list under it is kept as it was, scrolled where it was. While
  the editor is up the button that adds a dish is away.
- **The bar says the revision under the name**, small, as on every size of screen: it stood beside the name on a
  wide one, where the name moved as the menu was read.
- **An option's two name boxes are as wide as their card at most.** They ran 10 points off a phone's edge.
  With large type the Default button and On sale go to the next line instead of off the edge.

## A menu just saved

- **The Save button says "Saved" on the green of what is done, with the app's mark for it**: the tick on a
  shape that springs in once (`one-look.md`, "A moment for what was done"). It stays until the next change
  is typed. On a phone the round Save button has the same green and the same mark.
- **Only a save made here has it.** The editor opens with a plain "Saved", a save the hub refuses leaves no
  mark, and a change typed and taken back does not bring it again.
- **The button is as wide whatever it says** ("Saved", "Save 1", "Save 12"), and the mark stands in the
  room of the sign it replaces. The buttons before it in the bar used to move a little as the first change
  was typed; they are where they were (`nothing-shifts.md`).
- **The line at the foot says "Saved 1 change."** for one, where it said "1 changes".
- On a device set to reduce motion the mark is simply there.

## The history says what was changed

**History**, in the editor's bar, lists every save of the menu, the newest first. Until 2026-12-28 it showed the
hub's own log row by row: "update item_variant quart", "base_price: 14.95 → 15.95", at the time of London, the
same dish a row for each of its sizes. Now it reads as a person would tell it:

> **Today at 9:05 AM**
> Saved by Mike
> **General Tso's Chicken**: Quart: $24.95 to $25.95. Prints at: Wok 2, as its category before.
> **New dish: Crab Rangoon**: 8 pieces: $8.95.

- **A save says when it was and whose**, in the words of the page of the prices that changed
  (`price-changes.md`): prices that started by themselves on their day say who kept them, and what they were
  called ("Winter menu · Kept for this day by Mike on Dec 1").
- **Everything of one dish is under its name**: its prices, its places on the menus, what it asks for, where it
  prints. So it is with a category, an option group and a menu. A sign before the name tells what was put on the
  menu, what was taken off it and what was changed.
- **Things are called what the menu calls them now**, and what has left the menu what it was called last.
- **What was there before is said with what is there now**: "Pick at most: any number, 1 before".
- **Dragging rows is one line**: "Its dishes stand in another order", not a line a dish.
- **A save says forty things at the most**, and how many more there were ("and 211 more"): the menu's files read
  in may touch every dish.
- **Thirty saves at a time.** "Older saves" at the end of the list goes on. Where they do not come the reason
  stands in its place, with Try again.
- **A hub from before this says so**: "This hub is older than the menu's history: update it (sudo hubctl update)".

Nothing is changed or put back from here: old prices go back from the page of the prices that changed.

## As a letter is typed

The editor is one screen, and a letter typed in any of its boxes is a change of the menu: the screen is built
again with it. Until 2026-12-28 that was all of it, and with the restaurant's own menu (539 dishes in 564 sizes) a
letter took the time of three pictures of the screen, so that what was typed ran behind the fingers.

- **A letter builds what says something else by it and nothing more**: the box it is typed in, its dish's row in the
  list, and the number on the Save button.
- **The list keeps its rows** (`SameAgain`, `lib/screens/same_again.dart`). Flutter passes over a widget that it was
  handed before, and only over the very same one: one that looks the same is built again, with everything in it. So
  a row is made anew when its words, its pencil or its light change, and is handed over as it was otherwise.
- **A box keeps its field** (`_WordsBox`, `_PickBox`, `_MoneyBox`). A field is more than thirty widgets, and an
  option group's page has up to a hundred fields. What is done with a letter is asked as the letter comes, of the page
  as it is then: a kept box never writes into what was open before.
- **A letter in Search builds the list, and nothing of the page beside it.**
- **The pages of all the costs and of all the prices keep their lines** the same way (`SizesPageState`): a figure
  typed builds its own line and its category's heading. A line says everything that it shows in `says`.
- **The menu is gone through once for a page, never once for each dish.** Every dish looking through all the sizes for
  its own was the largest part of a letter. `itemsByCategory`, `variantsByItem` and `optionsByGroup` give the whole
  menu's in one pass; `variantsOf`, `entriesOf` and `optionsOf` read lists that are kept until one of their kind comes
  or goes.
- **It is put in order once.** The dishes, the sizes and the options keep the order they were put in, and each letter
  only looks over them, two neighbours at a time, for one that was moved in its place.
- **It is compared with what was read once for each letter** (`changes()`): what wants to know of many dishes whether
  they are changed asks that answer (`keysOf`), and never compares them again. Every row is a copy that holds the very
  words of the one that was read (`copyRow`), so most of the comparing is a glance at each field.

## Good to know

- **Nothing moves by itself.** What moves is the editor coming up on a phone (a tap asked for it), a card
  under a finger, and the mark of a save (the tap on Save asked for it).
- **On a tablet and on a Mac the editor is one column.** Two columns of boxes need more room than is left
  beside the list; they come on a wide desk screen.
- **A part's heading is larger than it was**, so a dish's page is a little longer on a phone.

## Not done

- **All the costs on one page** keeps the look it had, and **All the prices on one page** has the same.
  Each is a table to type down, with rules of its own (`cost-per-dish.md`, `prices-page.md`).
- The box of what a check found, and the boxes that pick a station or a dish, are as they were.
- Dragging a dish to another place in its category. The editor did not have it.
- Three columns on a very wide screen.

## For developers

- `lib/screens/menu_editor/list.dart`: `_MenuEditorList` (the search box and what is typed in it),
  `_ListRow` (`icon`, `end`, `lines`, `off`, `changed`, `picked`), `_CategoryRow`, and `_InListPane`, the
  place of the button that adds, which is the pane's width and not the screen's.
- `lib/screens/menu_editor/parts.dart`: `EditorParts` (`lead`, `first`, `second`, `single`, `foot`,
  `across`; `twoFrom`, `isWide`, `widthIn`), `_Title`, `_Boxes` (`least` may name more places than there
  are boxes: an empty place keeps a lone box as wide as the one over it), `_note`, `_left`.
- A new page of the editor is an `EditorParts` of `ReportCard`s with a `ReportHeading` each, and says its
  columns. It makes no card, heading, rule or tick box of its own, and it is added to the list in
  `one_look_test.dart`.
- `ComesOver` (`lib/screens/comes_over.dart`) and `MiddleWords` (`lib/screens/middle_words.dart`) were the
  texting screen's own; both screens now share them (`one-look.md`).
- The mark of a save is `_SavedMark` in `view.dart`, lit by `_justSaved` in `saving.dart`, which `_changed`
  puts out. `_SaveWords` keeps the button's width.
- The keys of the editor are as they were. New ones: `editor-lists`, `editor-find`, `editor-none`,
  `editor-row:item:CODE` (also `category:` and `group:`), `part:NAME` on each card, `empty-detail`,
  `editor-under`, `editor-over`, `menu-revision`, `menu-save-words` (the Save button with words;
  `menu-save` is the phone's round one), `menu-saved`.
- A finder does not see a row the list has not laid out: scroll to a far row before tapping it.
- A new row of the list is made in `_listed`, through `row` or `page`, which keep it: all that it says goes into the
  record it is kept by, or it stands still as that changes. What it does when tapped is asked as it is tapped.
- The history: `backend/src/pos/menu/history.py` puts the rows of a save together under what they are of and says
  each change (`told`); a new column of the menu's tables goes into its lists `_ITEM`, `_PART`, `_CATEGORY`,
  `_GROUP` or `_OPTION`, or it is said as "Other details". `history_rows.py` reads the log (`audit_log`), where one
  save is the rows with one `at`. `GET /admin/menu/history?saves=&before=` is the call, `before` the number of the
  last save listed; `GET /admin/menu/audit`, the rows as they are, stays for apps from before.
  `price_changes.headed` heads a save on both pages. In the app: `lib/menu_history.dart` and
  `lib/screens/menu_editor/history.dart`, which decide nothing about the words.

## What is tested

`apps/pos_app/test/menu_editor_look_test.dart`: the rows of one make and the lit one; the two lists'
buttons with no tick; the pencil's kept room; a search that finds nothing, and the cross; a long menu laid
out a screenful at a time; the button that adds inside the list at three sizes, with the last row clear of
it. A dish's cards in one column in order on a tablet; two columns on a wide screen, and a size added
moving no card of the other column; boxes ending at their card's edge on a tablet and a phone; the four
pages running off no edge at six sizes, one with large type; an option group's cards on a wide screen and
its three boxes on a phone; Default as a lit button; the empty pane. On a phone the editor coming up over
the list frame by frame, the list where it was on the way back, a device set to reduce motion, and the
revision under the name. A menu just saved: the green button and its mark until the next change, the bar's
buttons measured still through a change typed and a save, the phone's button, a device set to reduce
motion, and a save the hub refuses. The lit row and the cards in the dark.

As a letter is typed: `apps/pos_app/test/menu_editor_frames_test.dart` counts what is built. A letter of a name
and of a price builds its own box and its own row and nothing else, one in Search nothing of the page beside the
list, a tap on another dish the two rows whose light changes, a figure on the page of all the costs or all the prices
its line and one heading; the menu is gone through once however many dishes it has, and again once a size came or
went, and put in order once. What counts as a change is there too, one case after the other: a name typed back is
none, a field in the place of another is one.

The history: `backend/tests/menu/test_history.py` changes every field the menu's editor has, one after the other,
and reads what is said of it, and reads a real log on a database; `apps/pos_app/test/menu_history_test.dart` holds
the box: its order and its words, older saves at a press, and what it says where a hub gives it none.

`one_look_test.dart` reads the code of the editor's pages: each is an `EditorParts` of `ReportCard`s, and
none has a card, a heading, a rule or a tick box of its own. What each box of the editor does is tested
where it always was (`menu_editor_test.dart`, `cost_per_dish_test.dart`, `option_cost_test.dart`,
`word_prices_test.dart`, `dish_names_test.dart`, `goes_with_test.dart`).
