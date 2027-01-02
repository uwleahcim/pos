# Nothing shifts by itself

The owner's rule, 2026-11-30, in his words:

> Don't have elements in the UI that pop out of no where or disappear that causes whole parts of the UI to
> shift. In the login screen, "enter your pin" disappears after inputing the first pin, which causes
> elements of the UI to shift. When the pos app cannot connect to the server/hub, a red banner pops up
> across the screen and shifts everything below it down.

And on 2026-12-01, with pictures of the box a walk-in's number is typed in:

> When entering guest information, "At least 7 digits" phone number text causes the elements below to
> shift down when it appears and then shift back up when it disappears.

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
- **While no hub answers and orders are only taken down** (ADR 6), the home screen and a check do the
  same through `WhileCapturing`, which rebuilds the bar alone, and only when that state changes. A check
  says "Nothing prints, cash only, prices are estimates" under its title. The home screen says it beside
  the Floor and Checks switch where a wide bar has room, under the name on a phone, and by its colour alone
  where neither fits. The red cloud in the same bar opens the whole card, as before.
- **A check that no hub can be asked about says how old it is in the same line of the bar:** "As read at
  5:02 PM", ahead of what the outage means for taking orders, and "Only what you added shows" for a check this
  device never read (`through-an-outage.md`). The line comes when the hub goes and goes when it is back, and
  the check and the menu under the bar stay where they are. When the hub is back, a check that was shown
  from this device's copy is drawn anew together with what hangs on it (the customer's line, the calls, who
  sits at the table), not ahead of them.
- **A list that cannot be read again says so in its bar, like every other.** The manager's log, Contests
  and the print log said it in a line of their own until 2026-12-24: over the entries of the manager's log
  when a search got no answer (it came and went with every word typed), over the boards of Contests when
  the hub dropped, and at the foot of the print log, over **Older prints**, where only somebody who had
  scrolled that far saw it. Their bars now turn the colour of trouble and say "The hub is not answering:
  this may be behind" under the title (`failedTitle` in `bar_note.dart`), until a read goes through. What
  a hub *refuses* (the manager's hour is over) is said in the same place in its own words; a phone's bar
  keeps the half before the colon or the full stop. While the print log's search box is the bar's title,
  the box says it on its own edge (`saying`, "Under a box" below). A screen that never read anything still
  says so in its middle, with **Try again**.
- **A place the hub could not fill says so in its own middle**, where its content would be and nothing
  else is (`one-look.md`, "A place the hub could not fill"). **Try again** puts the reading mark where the
  words were, and a dish's sheet stays the size it was while the hub is asked again.
- **What a box says about what is typed in it has its room from the start**: see "Under a box" below.
- **Words that change keep their place.** The sign-in pad's "Enter your PIN" stays while the PIN is typed;
  the dots under it say how far it is, each in a box that does not grow with its dot. The line under the
  camera's picture has room for two lines whatever it says. A line that only sometimes has something to say
  (the change due in the pay dialog) is drawn empty the rest of the time.
- **A card keeps its column.** Where a report has two columns on a tablet, the report says which card
  stands in which (`reports-look.md`). It is never worked out from how tall the cards are, so a longer
  list in one card, or a card that is there only some days, moves no card to the other side. The menu
  editor's pages say theirs the same way: a size added to a dish moves no card across
  (`menu-editor-look.md`).
- **A mark that comes while typing has its room from the start.** A row of the menu editor's list keeps
  the room of the pencil that says "changed, not saved yet" at its end, so the dish's words are no
  narrower once it is there. The Save button there is as wide saying "Saved" as saying "Save 12", so the
  buttons before it in the bar stay where they are as the first change is typed.
- **What is picked is as wide and as tall as what is not** (`one-look.md`, "A picked button is lit, with
  no tick"). Until 2026-12-24 the server picked for a table got a tick that made its button wider, and the
  names beside it moved at the tap. On **Deliveries** the line "Tap the bags that are leaving, then hand
  them to a driver." went away at the first bag picked, and every bag moved up under the finger that was
  on its way to the second: the line now stays. `table_servers_test.dart` and `drivers_test.dart` measure
  both.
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
  - **The phone cannot register** (the softphone is on, and the PBX refuses it or cannot be reached): a
    small red badge with a crossed phone on the corner of the **cloud**, across from the count of what
    waits (`StatusIcon` in `status_bar.dart`). Until 2026-12-24 it was a button of its own that came into
    the bar beside the cloud. On a phone that cost the home screen's buttons their size and a check its
    name ("Table A1" became "A1") for as long as the PBX was away, and gave both back when it returned. A
    tap on the cloud says what is wrong with the phone, as the button did; the badge has a ring of the
    bar's colour so that it stands clear of a cloud that is red itself.
  - **The hub's machine wants something done** (an old backup, a full disk): a red dot where the count of
    what waits stands on the same cloud, for a manager alone and only while there is no count
    (`hub-operations.md`, "What a manager sees of it in the app").
  On a check, **a dish on hold** (`hold.md`) is marked on its quantity box, which every dish has: the box
  turns amber and carries a pause mark over its corner. Where the dish said "not sent yet" it says "on
  hold" in the same place. Another screen's fire ends a hold, so a line of its own under the dish would
  have moved the dishes below by itself.
- **A bar holds the same buttons all night.** A button that came with the first party waiting and went
  with the last (the waitlist's, on a phone) moved the switch beside it each time: it is there all the
  time now, with its count on it. And the bar is the same from the moment somebody signs in: the home
  screen starts from the answers the last person at the screen had (`PosApi.quotesHeld`, `waitlistHeld`
  and their like) while it asks the hub again, so no button pops in beside the one a finger is on its
  way to. The first sign-in after the app was started has nothing to start from, and waits for its answers
  ("How a screen opens" below).
- **A check opens with what the screen has, and asks meanwhile** (since 2026-12-14). A tap on a table waited
  for the hub three times before the check stood there: for the courses and the seats before the screen
  came up at all, then for the order, then for its check. It opens at the tap now, with the courses and
  seats as last read (`PosApi.coursingHeld`, `seatsHeld`; the hub is asked again for the next check), the
  order and its check are asked for together, and the menu panel shows the menu as last read from its
  first frame (`menusHeld`), where it was empty until the hub answered. A dish's sizes and choices, once
  read, are kept across checks until the hub's feed says the menu changed (`lib/items_seen.dart`), so a
  dish tapped before opens with nothing asked. A menu saved since the last check is drawn a moment after the
  one the screen had: the same step a save makes on an open check. What else is on the check comes in one step:
  see "How a screen opens" below.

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
- **What became of a text to a waiting party, and what its guest answers, stand on the name's own line of the
  waitlist** (`PartyName`, `lib/screens/party_text.dart`; `waitlist.md`, "A text when the table is ready").
  Both come by themselves, so the line is as high with the words as without them, whatever letters a guest
  writes in. They are said in the longest form that fits beside the name, and not at all where none does:
  then the button beside Seat says it alone. That button turns from **Table ready** into **Texts** when
  another screen sent the text, so it is as wide for the one as for the other, and for a moment after it
  turned a tap on it does nothing (`PartyTextButton`).
- **Words that may grow to a second line have two lines' room from the start**: a delivery's line under
  the bar, which a driver taking the order and Shipday's word make longer (`linesTall` beside `wordsWide`
  in `bar_note.dart`). Room is kept by measuring, not by drawing words nobody sees: a hidden copy would be
  found by the tests and read out by a screen reader.
- **A line that grows while somebody types has the room of the longest thing it can say**: the line at the
  top of the page of every cost ("Cost typed for 12 of 564 sizes and 3 options", `cost-per-dish.md`) gains
  words and digits as costs are typed, and on a phone that takes it on to another line. Its room is that
  of the line with every size and every option costed (`longestCostsLine`, three lines at the most), from
  the start. There the longest words are drawn unseen under the line, kept from a screen reader
  (`_Room` in `lib/screens/menu_costs.dart`), as the lines that say what a size leaves are.
- **A mark that may come has its place before it comes**: with a food cost to aim for (`food-cost-aim.md`)
  a cost typed on the page of every cost can take a size over the aim. The line beside the box then gains
  "· $6.67 would meet your 30%", and its category's heading a flag with a count. The line has the room of
  that longest sentence from the start (`longestLeavesWords`, measured in the heavier letters it is said
  in), and the flag's place is laid out in every category's heading whether there is a flag in it or not
  (`_HeadRow`: the flag is drawn with no ink while it counts none), so the first size to go over moves
  nothing. The aim itself is read with the menu, before the page is drawn, never after. A heading that
  says the number its category aims for ("cost for 2 of 3 · aims for 15%") is long for a small phone: it
  takes the lines it needs and is never cut short, in the room of the longest count it can come to say
  (`_HeadRow.longestCount`), so a cost typed takes it on to no line more.
- **A line that no typing changes is read before the page is drawn, and then needs no room kept**: on the
  page of every price a price that waits for its day says so in a line beside its box, and its heading
  counts it (`prices-ahead.md`, "What waits, beside each box"). The editor reads what waits with the menu,
  as it reads the aim, and shows the menu once it has both: the line is in a row from the row's first
  frame or not at all, and a row with none is as it was. It changes with a press alone (Reload, Save, what
  was done on "Start on a day"); what another terminal keeps meanwhile is not read behind the page.
- **A box that needs a list to say a line asks for the list before it is put up**: the price box of Dishes
  sold says what waits for a size (`prices-ahead.md`, "What waits, where a price is typed"). The screen
  behind it holds no such list, and a line that came with the hub's answer would push the rows of the box
  down. So the opener asks first (`_behindPin(first:)` in `aim_from_sold.dart`) and draws the box with the
  answer; the rows drawn while the menu is read have the same line (`DishSizesBoxState.waitsToCome`), so
  the box has its height from its first frame. A slow hub makes the box come later; nothing in it moves.
- **A page of boxes says what is wrong on the box's own edge**: on the page of a food cost for each
  category (`food_cost_categories_screen.dart`) a box that holds 0 says "1 to 99" on its edge
  (`SaysInLabel`), and the sentence about it stands in the Save bar, which is on the screen already while
  anything waits. No line comes under a box, so no box under it moves. The grey number in an empty box
  (what its category goes by) changes as the box above it is typed in, in place.
- **A list that stands in two orders keeps its buttons still**: the list of categories of Dishes sold
  (`dishes_screen.dart`, `food-cost-aim.md`, "A category as a whole") rises from the bottom of the screen,
  so a list that came out taller in one order would lift the two buttons at its top, **Menu order** and
  **Food cost**, from under the finger that tapped one. Where it has the two buttons the sheet is as high
  in one order as in the other. And the count of the categories over their number stands inside the
  button of the categories, in the room its name leaves: the button is as wide and as high with the count
  as without, and the box beside it does not move.
- **What a first text goes as is said before a letter is typed** (since December 2026, `text-inbox.md`,
  "How it reads"): the line over the box of a conversation with a number that was never texted is there
  from the moment the conversation is up, in words that do not follow the typing. It came with the first
  letter and grew with the rest, and pushed the conversation up under the eye. The edge of that box is lit
  inside the box's own room, so the keyboard coming to it moves nothing either.

## How a screen opens

A screen that has asked the hub for something stands there for a moment without it: a hundredth of a second on
the restaurant's own wires, a tenth on good Wi-Fi. What it said in that moment was rarely so, and when the
answers came it stepped into place, under a finger that was already on its way. On 28 December 2026 every
screen and box was opened on a hub that takes a moment to answer, and every frame looked at. Location said in 26
rows that the hub was old, and moved 17 times. A check called itself "Order", and as its customer's note came the
menu went down by up to 97 points. The buttons of the home screen moved by 226 at the first sign-in of the day.
"Not enrolled", "0 tickets" and "wok1 + wok2 printer" stood there before anybody had been asked. So:

**A screen is drawn once, with its answers. Until then it says nothing about the restaurant, and what stands on
it already stays where it is.**

- **What this terminal holds stands from the first frame**, and is asked for again behind it: the home screen as
  the last person had it, a check's name, buttons and seats as the list of checks knows them, the menu, a
  conversation read before.
- **Everything else is asked for at once**, not one thing after the other (six calls at a time at the most), and
  drawn together when the last of it is there. Location took 43 trips to the hub in a row; it takes the time of
  about eight. A check took two and takes one.
- **It waits for a while and no longer**: 0.4 seconds for the home screen, a check and the list of reports, which
  are needed in a hurry, a second for Location and this device's Settings. Then it stands there with what has come.
  What has not says in its own place that it is being asked for, or comes into room that was kept.
- **Where no hub answers nothing is waited for.** The screen says so in its middle (`one-look.md`, "A place the
  hub could not fill"). This device's Settings, where the hub's address is put right, are there at once.
- **While it reads, the moving mark stands alone in the middle**, or a word that is so whatever the answer is. A
  count that is not known is not 0, and a list that was not read is not empty. The mark comes up once the wait has
  lasted 0.2 seconds, and fades in (`OnceItLasts` in `lib/screens/expressive.dart`): a page is there before that
  on the restaurant's network, and the mark was a blink at every page that was opened.
- **A button that needs the answer stands in its place from the start and takes no tap until it is there**, as
  those of a check's bar do.
- **What was lost on its way is not "there is none".** It is asked for again two seconds later
  (`which-backend.md`), and where its place would say something else meanwhile, that place says why.

How each of them does it:

- **The home screen** (`lib/screens/orders/opening.dart`). At the first sign-in after the app was started, and
  for the first manager, whom alone the hub tells of the online orders, nothing is drawn until the waitlist, the
  reservations, Shipday, the staff, the quote times, the online orders and the checks have answered.
- **A check** (`lib/screens/order/opening.dart` and `reading.dart`). The list of checks hands it what it knows
  (`OrderScreen.known`): a tab and a to-go order have no courses and no seats, so the bar over the menu is right
  from the first frame. What is under the bar comes in one step where something hangs on the check that only the
  hub can say: the note, tags and points of the customer at its number, their texts and calls, the party that the
  host seated. They are asked for together with the check (`_readLines`). On every other check the menu is there
  at once. What this screen sent meanwhile stays laid over the check: the outbox is told what the read shows only
  when it is drawn.
- **A new check** has all its buttons from its first dish on. What a hub does for a check (split it, move a dish,
  hold one back, mark it tax exempt, put it in bags) it says with each check it gives, and a new one has none until
  the hub has answered the first dish: **Split** came in then and pushed **Bill** and **Labels** aside, and **Bags**
  pushed the chips after it. So a check that no hub gave yet is laid out by what the last one was given with
  (`PosApi.checksDo`, `CheckDoes` in `lib/menu.dart`), which is kept on the device for the first check after a start
  of the app. The line for a phone order's recorded calls goes by the same (`PosApi.recordsCalls`).
- **Location** (`location-settings.md`, "How the page opens") and **this device's Settings**
  (`lib/screens/settings/opening.dart`). Settings is there at once where no hub answers, and a row that would ask
  the hub says from its first frame what will come of it (`_until` in `lib/screens/settings/state.dart`): a line
  that grew as its call failed pushed the rows under it down.
- **Printers** asks for the printers and the stations together: a printer is called by its stations' names.
- **The list of reports** (`lib/screens/reports_hub_screen.dart`) comes up once the hub has said what is sold out, how
  the website's orders stand and how the contests do. What **Online orders** says of itself takes one line or two, so
  every report under it moved by a line as that answer came, and the finger was on the next one.
- **The menu editor** has its revision in the line under its name, on every size of screen; it stood beside the
  name on a wide one, and moved the bar's words as it came. **Guests** brings each of its four lists with its
  number. **Runs** says no day before the hub has said which it is. **The pickup board** puts what is being made
  under what is ready once it has both.

### For whoever adds a screen

`test/opens_test.dart` opens every screen of `test/every_look.dart`, on a phone and on a tablet on its side, on a
hub that takes 10 milliseconds for each answer (`Near` in `test/hub.dart`), and looks at every frame until the
last answer is there. It fails for whatever stands elsewhere a moment later, and for words that were said for a
moment only, each by its name. A new screen on that list is opened with the rest. Words that may give way are on
two short lists at the top of the file, each with the reason.

A list or a report that reads one thing needs nothing for this: the mark, and then the page. A screen that asks
for several asks for them with one `Future.wait` and draws when it is through. One that may not be held up by a
slow answer says how long it waits (`_patience`), and has a test on a hub where one answer is slow and one where
none comes: `home_opens_test.dart`, `check_opens_test.dart`, `settings_opens_test.dart`,
`location_opens_test.dart`, and `reports_hub_test.dart` for the list of reports.

## What a tap opens

A tap may make room: a row unfolds, a sheet comes up from the foot of the screen, a box stands over it. What it may
not do is come up small, with a mark in it, and grow a moment later around what the hub said, with its buttons going
from under the finger. On 28 December 2026 every box, sheet and row that a tap opens was opened on a hub a tenth of
a second away. The box of a dish's options grew so: its name went up by 273 points, and Add down by as many. On the
board of what is sold out Done went down by 240, and the row of a guest pushed the rows under it down twice.

- **A box comes up whole.** The screen behind it darkens at the tap, so the tap is seen to be taken. The box is
  drawn once it has what it shows, or after 0.2 seconds with its mark where it has not, and takes no tap before
  that (`ComesUpWhole` in `lib/screens/comes_up_whole.dart`).
- **A row opens with what it opens to**, or after the same 0.2 seconds without. Tapped again meanwhile it stays
  closed. A guest who is open stays open as they were read when the list is read again.
- **A page** is a screen: "How a screen opens" above.
- **The tray that asks a dish's size and choices** comes up under the menu with every question in it, and the menu makes
  room for it once. The dish that was tapped stays in view over it.
- **What is missing stands where the answer will.** The sheet of a dish that waits for its rice said "Choose rice" on
  a line of its own under the total, and the line went as the rice was picked: the sheet was that much shorter, and
  everything on it moved under the finger, at every lunch special. It stands in the total's own place now, which is as
  tall for the one as for the other and for "estimated" (`_Total` in `lib/screens/menu/item_sheet.dart`). The sheet
  of a dish that comes with another (the roll in a combination) said nothing at all, and its Done was grey: it says
  the same words now, in room that is there from the start wherever something can be missing.
- **A picture has its room before it is there.** The page of a PDF from a customer's text was read, decoded and only
  then as tall as it is, so the pages under it went down one by one. Each has the room of a sheet of letter paper from
  the start, and a page that cannot be shown says so in that room.
- **Words that become other words by themselves keep the room of the longest** (`tallestOf`,
  `lib/screens/words_room.dart`). While a face is enrolled the box says "Hold still", "Turn the head a little: to a
  side, up, down" or whom it takes the person for, several times in a few seconds, and each time it grew or shrank by
  a line around the picture somebody was looking at. Its button is as wide as "Stop here" while it says "Cancel": it is
  the hub's answer that changes it, with a finger perhaps on its way.

`test/boxes_open_test.dart` opens every box, sheet and row on the lists of `every_look.dart` and `every_box.dart`
that a tap opens, on a phone and on a tablet on its side, with a hub 100 milliseconds away, and fails for whatever
stands elsewhere once the last answer is there. A new box that reads something first puts itself into
`ComesUpWhole(ready: …)` and is on `every_box.dart` already.

## Something else looked for

Flutter keeps a list where it was scrolled to, whatever stands in it by then. A server who typed "ch" on the menu,
scrolled down what it found and typed on looked at the end of what "chi" found, with the best of it out of sight
above; a tap on "Ready" over the checks did the same. It was slow as well: every row between the top and that place
was built first, and in the menu editor, with the restaurant's own 539 dishes, that took up to six frames of the
screen a letter. On 28 December 2026 a letter was typed into every search box of the app, and every chip over a list
was tapped, with the list scrolled down: fourteen lists stood somewhere in the middle afterwards. So:

- **Something else looked for starts at the top of its list**: other words, another chip, other days.
- **What was found stands first in its list.** What a page is for, and what can be done with all of it, stands over
  the whole list. Over what was found it took the few lines that a phone shows with its keyboard up: a search in all
  prices showed one. There the buttons come after what was found, and the words not at all.
- **The whole list comes back where it was** once nothing is looked for any more, with what was typed in its rows,
  and after a search that found nothing too. Four lists came back at their top after one of those: the menu's
  categories, the checks, the texts and the reports.
- **It is back at once.** The hub finds a word in the texts, so the page kept only what the hub had said last: with
  the box emptied after a search that found nothing it said "No texts yet" until the hub had answered, and for good
  where none did. A list whose search the hub does keeps every row it had beside what was found.
- **What was opened from a list leaves it where it was**: the page of a dish, a conversation.

A list that shows only what is looked for stands in `FromTheTop(of: …, child: …)`
(`lib/screens/from_the_top.dart`): `of` is what is looked for, the words and the chip together, and null where the
list is whole. It goes around the whole of what stands there, the words "Nothing found" too. The whole list is kept
behind what was found, neither drawn nor built, and has by the time it is back whatever was changed meanwhile.
Nothing else is needed: no controller, no key that remembers a place (the boxes to type in on its rows would come up
scrolled too), no jump to the top (a list whose rows are not all as tall ends a little under it).

A page whose rows come from the hub starts again with a key of its own for each reading (`_picked` in the reports).
The grid of the menu's own Search and the print log have a controller already, and send that to the top; the menu's
categories are taken down for a search, and their controller remembers where they stood (`keepPlace`).

What is kept behind something else stands in `KeptBehind` (`lib/screens/kept_behind.dart`): a whole list behind what
was found in it, the page of Location and of Settings behind what their search found, and a phone's list behind the
page that came up over it (`ComesOver`). What is done to the page in its place does not reach it. A tap at the top of an iPhone's or iPad's screen brings a page back to its top, and did
so with the list behind it, which had lost its place by the time it was back. And the keyboard that was up for the
Search of a list stayed up over the conversation or the dish opened from it, with what was typed going into the box
behind.

`test/from_the_top_test.dart` holds each of those lists to it, and every whole list to the place it had, after a
search that found nothing; `test/kept_behind_test.dart` holds what is behind.

## Under a box

Typing is the person's own act, but the line it brings under the box is not what they asked for, and it
moves the next box and the buttons while a finger is on its way to them. A box says what it has to say in
one of four ways (`lib/screens/under_a_box.dart`), by how dear the room is where it stands:

- **A line that is always there**: `helperText: words ?? ' '` in the box's decoration. An empty line stands
  under the box until there are words for it, and a mistake (`errorText`) takes that same line. For a
  dialog, where one line costs little: every PIN box (`PinPrompt`), the pay dialog, a comp or discount, a
  new text's number, points given by hand or spent, the guest display's "Dollars on a check under".
- **The box's own label says it, and there is no line**: `InputDecoration(...).saying(wrong)`. The label on
  the box's edge becomes "Not a price", in the colour of a mistake, with the box's outline; when the figure
  is right again the label is back. For places with no line to spare: a price or a cost in a row of the
  menu editor (`_MoneyBox`), the price typed for an off-menu dish, a custom delivery fee in an order's
  details, the six boxes of tip suggestions. Only for a box whose label can be done without for a moment.
  The words stay on the edge when the box is left, also where it is empty (a price box that was emptied):
  inside the box, at the size of what is typed, "Not a price" does not fit a box made for a price.
  An email address that does not look like one is said the same way in an order's details, without the
  colour of a mistake: it is kept as typed all the same. A note about the customer that the hub did not
  keep is said so too, in the same details (since 2026-12-25): "Not saved. Try again." stands on the edge
  of the note's box, in place of what the box is for, until the note is kept (the tick in the box tries
  again) or is put back as the hub has it. It was a line under the box that came with the failure and went
  with the next letter typed, and the customer's latest orders and every button under them moved down and
  up by it. This leans on the app's look: its boxes are
  outlined (`PosTheme`), and words on the edge of an outlined box take no room. A test that measures such
  a box pumps it in `PosTheme.light()`; under Flutter's own look the words would stand inside the box and
  make it taller.
- **What the hub says of what was typed goes in room that is kept** (`KeptRoom`): who is at a number, their
  points, a bonus that is due, their tags. Those lines come with the hub's answer and go with the next
  digit, so room they took once is never given back: the place is as tall as the tallest it ever held
  while the app runs, and is there before a digit is typed the next time. A restaurant that says less of a
  guest (no points, no tags) keeps no empty room for them.
- **Help under a box is as tall as the tallest thing that will stand there** (`LineUnderBox`): for help of
  more than one line, where other words take its place while somebody types and all of them are known
  before. The line takes the lines its words need, is never cut with dots, and from the start is as tall
  as the tallest of them at the width it has. The two boxes of a terminal's **Settings** (since
  2026-12-25): the help under **Device name** gives way to "The hub already has a screen named ..." while
  a terminal is set up, and the help under **Hub addresses** to "Line 2 is not an address". Each was
  one line until then, and on a phone the help was cut with dots ("Hub first, then the standby hub, then
  the cloud…"), since a second line would have come and gone with the note. What the name of the second
  box said after its first two words ("one per line, in failover order") is said in the help under it: a
  name on the edge of a box is one line and no more.

**The wait the hub suggests for a new party** (`waitlist.md`, "A suggested wait") is such a line too: it
comes a moment after the question opened, while the name is typed, and goes with a tap on a size the hub
suggests nothing for. The question stands in the middle of the screen, so a line more moved everything in
it: the title up, the phone box, the note and both buttons down. Its room is kept (`KeptRoom` in
`party_dialog.dart`), for a new party only; a party that is put right is suggested nothing and keeps none.

**The box a walk-in's number is typed in** (`GuestNumberDialog`) uses the first and the third. The line
under the phone box is always there: empty, then "At least 7 digits", then how often the guest at the number
came ("7 orders since Nov 2026, the last yesterday"), which stood under the name box before and pushed the
buttons down when the hub answered. It is one line whatever it says; on a small phone a long one ends in
"…". Points, a bonus and tags stand under the boxes in kept room. A tab has no name box, so the line for the
name the hub has for the number is there from the start.

**The name of a date or a slow time** (Points, under Location): the example under the box ("Such as Early
bird…") stays from the tap that opened the box until the name is taken off or the rules are closed. It used
to go with the first letter typed, and pulled every row under it up.

**The box a dish is found in** (`DishFinderDialog`: 86 a dish on Today, the dish of a contest, a dish for
points) had the dishes it found under the box that is typed in, and the whole question stands in the middle
of what the keyboard leaves. So every letter that found more or fewer dishes moved the typed-in box itself:
by 88 points on a phone between nothing typed and six dishes found. The room of the dishes offered (six
rows) is there from the start (since 2026-12-25), whatever is in it: the dishes, the reading mark, "The
dishes that match show here." before anything is typed, that no dish is called that, or that the menu could
not be read. What is taller than the room scrolls in it: six rows of which one also says what is left, or
words on a narrow phone with large type. Where the keyboard leaves a short phone less than six rows, the
room is as tall as what is left, the dishes scroll in it and the box stays in sight; before, the box
scrolled away with the dishes.

A new box: if words can come under it while somebody types, give them one of these three, and measure it
in a test as `under_a_box_test.dart` does.

## Behind a box that is typed in

A box that is typed in brings up a phone's keyboard, and the screen behind it gave way to that as well: under
the dimmed glass the menu folded and the map of tables was drawn again at another size, there and back, for
every PIN, number and note. Nobody types on that screen. So **the check and the map of tables stand still
behind a box** (since 2026-12-27, on every device): they give way to the keyboard only while something on the
screen itself is typed in (`RoomToType`, `lib/screens/room_to_type.dart`, which tells the screen's `Scaffold`
when). What a phone held sideways does with the room is in `how-much-fits.md`, "Typing on a phone held
sideways". A screen with nothing of its own to type in never gives way to it
(`resizeToAvoidBottomInset: false`): the split screen, behind the box that takes one guest's money.

## Motion

The owner, 2026-12-04: "Animations should be used to help guide function." Motion and this rule want the
same thing, a screen that can be trusted under a finger, so motion is held to it:

- **Something moves only when the person at the screen asked for it**: a tap opened it, a tap put it
  away, a tap went to another screen. Nothing moves because the hub answered, a text arrived or a timer
  ran. News stays a mark on a button.
- **What moves is the thing that was asked for, not what is around it.** The details of a to-go order
  lie over the check and the menu, so they can come out from under their line and fold back into it
  (`lib/screens/fold_away.dart`) without one dish moving. Something that comes by itself and would push its
  neighbours while it grows is not animated to make the push look better: it is given kept room, or laid
  over. A row of a list that the person opens with a tap is another matter: the tap asked for the room it
  takes, so the lines below go down with its edge instead of jumping (`Unfold`, `motion.md`), and never
  further than they will stand. Where that tap also folds what is open above the row, the list goes back
  by what folds, so the row that was tapped stays under the finger (`motion.md`, "What was tapped stays
  under the finger").
- **Motion says where a thing came from and where it went.** A sheet comes out of the line it belongs to;
  an arrow turns towards what it opened; a screen comes out of the row that was touched and goes back
  into it; the count of a dish just rung gives a small jump where the dish went. A move that says nothing
  (a fade for its own sake, a bounce on something nobody touched) is left out.
- **It is short**: about a third of a second to come, less to go, and what is going takes no touch on its
  way. `PosMotion` (`lib/screens/expressive.dart`) has the times and the curves; a new move uses them.
- **A device set to reduce motion gets none**: `MediaQuery.disableAnimationsOf(context)`, as `FoldAway`
  asks it, and as `PosPageRoute` does for every screen that is pushed (`one-look.md`).
- **A screen nobody works at is the one exception.** The guest display and the pickup board are watched,
  not worked: no finger is on its way to anything on them, and all they show comes by itself. There a dish
  just rung or an order just ready may rise in its own room and stand lit for a moment
  (`motion.md`, "What comes to a screen that is watched"). It takes no room and pushes nothing, and it is
  not carried to a screen where orders are taken or tickets are bumped.

- **On a kitchen screen a move answers the tap at it, and nothing else.** Done takes a ticket away and the
  ones left glide to their places; the tick of a dish just tapped jumps; Recall jumps for the ticket it
  took (`motion.md`, "A kitchen screen answers the tap"). The glide is drawn and not laid out: every
  ticket is in its new place for a finger from the first frame, so no button is anywhere but where it
  will stay. A ticket that comes in, or that another screen finished, moves nothing: the new one is simply
  there with its minutes in the theme's colour, a mark and not a move. And what a ticket says later takes
  no new room: its minutes have the room of three figures from the start, its coloured edge is drawn over
  it, and the pass's station pill keeps the room of its tick.

- **A paper that comes out of its printer is drawn coming, not laid out coming.** In the print layout
  editor the paper comes down out of a slot when another paper is asked for (`motion.md`, "A paper comes
  out of its printer"). Its box is the whole paper's from the first frame, so nothing beside it or under
  it moves, and a change to the layout, which the hub answers a moment later, moves nothing at all.

Every move the app has, and what each one says: `motion.md`.

## What is tested

`apps/pos_app/test/nothing_shifts_test.dart` holds the rule as positions that must not change: the sign-in
pad through digits, a wrong PIN and the camera's words; a PIN box before, with and after "Wrong PIN"; the
home screen, the floor map, a check, a list and the kitchen screen as the hub goes and comes back; the
home screen as the kitchen gets busy and online orders want a look, and in the first frame after the next
person signs in; a check as food gets ready and goes out, as a call is recorded and a text arrives, in the
first frame that shows it (on a hub that takes a moment, and on one too slow to wait for), and as a driver
takes its delivery; and the bar's own line at every size of type. How a screen opens is held by the tests named
in "How a screen opens". `today_test.dart`, `catering_test.dart` and `texts_test.dart` hold it
for their screens, and `kitchen_stations_test.dart` for the window under a kitchen screen's name (the
tickets as it opens, its buttons as a station is picked, and an answer of the hub's that comes while it is
open). `kitchen_screen_test.dart` ("the look, and what moves for a tap") measures every ticket as one
turns amber, as its minutes pass 10 and 100, and as a new ticket comes in; `kitchen_pass_test.dart` the
station's pill and the dish beside it as the station says made. A new screen that can fall behind the hub
says so with `BarTitle` and adds its case.

`reading_nothing_failed_test.dart` measures a dish's sheet before, while and after the hub is asked for the
dish again.

`trouble_in_the_bar_test.dart` measures the manager's log, Contests and the print log as the hub goes and
comes back with the list on the screen (and as it refuses). `phone_status_test.dart` measures the bar as
the phone drops and registers again. `wait_suggest_test.dart` ("Nothing under the waits moves") measures
the question for a new party before and after a hub that answers when the test says so.

`look_leftovers_test.dart` ("A terminal's Settings on a phone") measures both boxes and the card under
them as the hub's note comes and goes under a name of four letters and one of forty, and as a line that is
no address is typed and put right, on a phone and on a small phone with large type, in the letters a device
draws; and that the help is whole at each size.

`under_a_box_test.dart` types a walk-in's number digit by digit against a hub that answers when the test
says so, and measures the title, both boxes and the buttons before, with and after every line; it opens the
box a second time to see the kept room is there from the start. The other boxes are measured where they
were already tested: `delivery_fee_far_test.dart` (a custom fee), `typed_dish_test.dart` (a typed price),
`cost_per_dish_test.dart` (the menu editor; `menu_editor_look_test.dart` measures its list's rows and its
bar through a change typed and a save), `order_details_test.dart` (an email address),
`guest_display_test.dart`, `points_by_hand_test.dart`, `spend_points_test.dart`, `slow_names_test.dart` and
`date_names_test.dart`. Each was seen to fail with its fix taken out.

`to_go_details_look_test.dart` measures the note's box, the orders and the buttons under it in a to-go
order's details, on a phone and on a small phone with large type, through a note the hub does not keep,
typed on, and kept. `pin_no_hub_test.dart` measures the two
boxes that ask for a manager's PIN (an approval on a check, the back office) with no hub answering: "The
hub is not answering" stands in the line where "Wrong PIN" does, and the box, its keys and Cancel are where
they were. It measures in the letters a device draws, since a test's square letters give those words a
second line that no phone gives them.

`typed_on_its_side_test.dart` measures the check and the map of tables behind a box with the keyboard up, on
a phone held sideways, an upright one and a tablet.

## Not done yet

These still take room when they come, and give it back when they go. Each needs a new home that was not
obvious enough to pick without the owner, so they are listed instead of guessed at:

- **On the home screen**: the **To go** button names the caller while a call is on the line and for a
  little after ("To go · 781 555 0142"), and grows to the left for it; on a phone the **Tab** button beside
  it gives up its word then. Over the floor map, the count of tables that need a look stands at the end of
  the rooms' row only while there is one (the rooms' names scroll under it; none of them moves).
- **On a check**, what is left after December 2026:
  - **The kitchen's word under a dish** ("ready 6:50 PM", "went out 6:52 PM") is a line of its own under that
    dish, and the dishes below it move down by it when a cook ticks. It wants a place on the dish's own
    row; which one is the owner's to pick.
  - **A line that somebody else's work adds while the check is open**: an allergy another terminal noted,
    a party the host seats on the table, a guest's number, a first call recorded with a table's check or
    a tab. Each is there from the first frame when it was already so as the check opened.
  - **An order that is only being opened** (To go, before anything is rung in) asks about its customer as
    the number is typed: their note, their card and the Text line come then, as a side effect of typing.
  - **A hub slower than four tenths of a second** to say what it knows of the customer, or an answer of it
    that was lost: the check is drawn without those lines, and they come when it answers.
- **Deliveries**: the line that says Shipday is in trouble. **Texts**: the lines that say Twilio is.
- **The waitlist**: the row of booked tables still to come stands over the first party. It is there from
  the first frame when a table is booked, but the first table somebody else books for today, and the last
  one that sits down, bring it and take it away while the list is up.
- **The to-go details**: the customer's card and the booked-tables card. The details of an order taken
  earlier ask the hub when their arrow is tapped, so the cards come a moment after the details are out and
  push the buttons under them (Counter, Phone, the language, Pickup, Delivery) down; they go, and the
  buttons come up, when the number is typed over. Kept room (`KeptRoom`) was tried for them on 2026-12-25
  and not kept: a card is as tall as the customer's latest orders make it (up to five, each with **Same
  again**), so the room would be that of the tallest card of the day, and every caller the hub knows less
  of, and every order with no number, would have that much empty room over its buttons, which on a small
  phone puts them under the screen's edge. Two other homes are the owner's to pick from: the cards at the
  foot of the details, where they push nothing, or the hub asked as the check opens, so that the cards are
  in the details from their first frame (a lookup also fills an empty name and address, which must then
  wait for the details to be opened).
- **Dialogs**: the line that says a save failed, in some thirty of them. It answers the person's own tap on
  Save, which is why it was left; reserving a line in each is mechanical work.
- **A refusal longer than one line** in a PIN box on a small phone set to large type: it wraps, and the box
  grows by that line.
- **Under a box**, what is left after December 2026:
  - **Words under a box that run to a second line** where the box is narrow or the type large: what points
    are worth as a figure is typed (Points under Location, spending points), a long refusal. The line is
    there from the start; its second line is not.
  - **The first guest with points, a bonus or tags** a terminal shows in the Guest's number box since the
    app was started: those lines make their room then, once (`KeptRoom` cannot know before the hub says).
    The first wait the hub suggests for a new party is the same.
  - **A terminal's Settings**: "Not used: ..." under **Hub addresses** names what was typed, so it is
    as long as that, and no room can be kept for it. With one address it stands in the help's room on a
    phone; on a small phone with large type it is a line longer than the help, and the cards under the box
    move down by that line while it stands.
  - **The manager's log**: the line under its search box says "The newest first." and, once a word is
    typed, "Entries holding every word, the newest first.", which takes a second line on a small phone set
    to large type.
  - **Texts**: the count of letters that comes under a very long text near the limit, and "Too long for one
    text".
  - **A comp or a discount on a small phone**: why it cannot be applied stands over the buttons there, and
    comes and goes as the figure is typed. On anything wider it stands beside them.
  - **The to-go details**: the line at the foot of the form that says what a send still misses ("Type the
    delivery fee.") goes when it is typed; a form scrolled to its end moves by that line.
  - **Points under Location**: what a row of dates or slow times says grows to a second line as its name is
    typed.

Things that open because the person tapped them (a section, the seating bar on the floor, the time clock's
note at sign-in) are within the rule and stay.
