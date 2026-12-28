# New prices that start on a day

You type the new prices today and say the day they start. Until that day everything rings at the price it
has now. On that day the POS puts the new prices on the menu by itself, before the first order of the day,
with nobody touching it that morning.

Since 11 December 2026 (the Toast comparison). It follows "All the prices on one page" and "Every price
raised by a percent" (`prices-page.md`) and "The prices that changed" (`price-changes.md`). **The hub and
the app: update the hub first (it brings migration 9, one new table), then rebuild the apps.** Since 12
December 2026 what waits can be changed before its day ("Changing what waits" below): the hub again first
(migration 10, one new column), then the apps. Since 13 December 2026 a price that waits says so beside its
box on the page of every price ("What waits, beside each box" below): the apps only. Since 14 December 2026
prices can be kept with a last day ("Prices that end by themselves" below): the hub first (migration 11,
three new columns), then the apps. Since 15 December 2026 prices whose days are over can be kept again for
new days ("Use holiday prices again" below): the hub first (no migration), then the apps. Since 15 December
2026 as well, prices are kept under a name ("A name for a holiday's prices" below): the hub first (migration
12, one new column), then the apps. Since 21 December 2026 holiday prices can be ended early with one
press, and prices that wait can be started early ("End holiday prices early" and "Start prices early"
below): the hub first (no migration), then the apps. Since 24 December 2026 new prices kept for a day on
which prices already wait can be added to those ("Add to prices that wait" below): the hub first (no
migration), then the apps. Since 28 December 2026 the prices a menu has of its own (Lunch's) can wait for a
day with the rest ("The prices a menu has of its own" below): the hub first (no migration), then the apps.

**Nothing starts that you did not keep for that day**, what waits is listed with its day and can be changed
or taken back before it, and what is rung already keeps its price. **Nothing is sent anywhere**: the POS does not
change the menu on your website or a printed menu, and it tells no other company a price.

## Keeping new prices for a day

1. A manager opens the **menu editor** › **All the prices on one page**.
2. **The new prices go into their boxes** as they would to be saved today: typed one by one, or with
   "Raise or lower prices". Do **not** press Save.
3. **Start on a day**, the button under the note at the top of the page, between "Raise or lower
   prices" and "Prices that changed" (on a phone the three stand one under the other). The screen it opens
   says at its top how many new prices stand in the boxes: "New price for 2 sizes and 1 option", or "New
   price for 2 sizes, 2 Lunch prices and 1 option".
4. **Pick the day**: a calendar opens, on tomorrow. The days it offers run from tomorrow to a year from
   today (before 4 in the morning "today" is still the day of last night's service). The button then
   says the day, "Fri, Jan 1, 2027".
5. **Keep for that day.** The screen says "3 new prices wait for Friday, January 1, 2027. Until then
   everything rings as it does now.", and the prices are in the list under it.

Between the two stands the button of **the last day**, which says "No last day": prices kept that way stay
until you change them. For prices that are to end by themselves, see "Prices that end by themselves".

Once they are kept, **the boxes of the page go back to the prices the menu has today**, so that a Save
afterwards does not put on the menu today what was meant for the day. Anything else typed in the editor
and not saved (a name, a cost, a new dish) stays as it is, to be saved as always.

## What waits, and taking it back

The same screen lists **what waits for its day**, the soonest day first. A line says the day and under it
who kept the prices, when, and how many go up and down: "Starts Friday, January 1, 2027", "Kept today by
Mike · 10 prices go up, 1 goes down". A tap opens a set to every price in it, in the order of your menu,
with **the price the menu has now and the price from that day**: "Chicken Wings, 6 pieces" and "$9.95 to
$10.50". The prices a menu has of its own follow the dishes, under "ON LUNCH", and the options come last, by
their group.

- **Take back** takes the whole set back after asking once: it never starts, and the menu keeps the prices
  it has. A set that has started cannot be taken back; a price it brought is changed like any price, in
  its box, with Save, and all of them go back at one press from "Prices that changed"
  (`price-changes.md`, "Put the old prices back").
- **A price in it, or its day, can be changed** while it waits: "Changing what waits", below.
- **Print** prints the set where the bills print (or at the printer this screen keeps for its bills),
  headed **PRICES TO START** with the day: to read from while the website's menu and the printed one are
  made ready for that day. The print log lists it as a "Price list".
- **The mark on "Start on a day"** on the page of every price is the number of sets that wait.
- **Read again**, at the top right, reads the list again. A set kept, changed, taken back or started at
  another terminal while the list is up moves nothing: the button gets a dot at once, and the list is the
  new one once you press it. (With two hubs, a terminal on the other hub gets its dot with the next change
  of the menu, or reads the new list when Read again is pressed.)

## What waits, beside each box

You open the page of every price to change the wings, and the page tells you that the wings already have a
new price waiting for January: you do not have to open the list to find out.

- **A price that waits says so beside its box**, with the amount and the day: "$10.95 waits for Fri, Jan 1,
  2027" (the year is said of a day of another year). On a desk it stands right of the box, over the line of
  what the price leaves; on a phone under the size and its price. What an option adds says it the same way.
  A price kept with a last day says that day too, "$12.95 waits for Thu, Dec 31, until Fri, Jan 1, 2027",
  and once such prices have started, the price from before says when it is back: "$9.95 comes back Sat, Jan
  2, 2027". A menu's own price says it in its own line ("On Lunch"), for itself: a new price that waits for the
  size is not one for Lunch.
- **A heading says how many of its prices wait**, under its count: "2 wait for a day". The page opens with
  its categories closed, so this is where you see which to open.
- **The box still holds the price the menu has today**, and you can type another and Save it. It rings
  from then on, and **on the day the price that waits replaces it**: that is what the line is there to
  tell you. To change the price that waits, or to take it out, press "Start on a day" ("Changing what
  waits", below).
- **A row with no price that waits is as it was**, and so is a heading with none under it.
- **The page says what waited when the menu was read**: as the editor opened, after Reload and after a
  Save, and what you did on "Start on a day" once you are back from it. A price kept, changed or taken back
  **at another terminal** while the page is open is not said until then; nothing on the page moves by
  itself, as the menu in the editor does not. Reload reads both again.
- The page only says it. **It changes no price and nothing that waits.**
- A hub older than 12 December 2026 lists what waits without naming each price: its sets are counted on
  the button, and no line stands beside a box until the hub is updated.

## What waits, where a price is typed

You open the wings to fix their price, on their own page or from Dishes sold, and the box you type in
tells you that $10.95 already waits for January.

- **On a dish's own page** in the menu editor, a size whose price waits says so at its price box, in the
  same words as the page of every price: "$10.95 waits for Fri, Jan 1, 2027". On a desk it stands close
  under the price box, over what the size costs to make; on a phone it has its place in the row of the
  size, right after the price and before "On sale".
- **Further down that page, under "On the menu"**, a price a menu has of its own says it under its box, in
  the same words.
- **On an option group's page**, an option of which a new amount waits says it in its own row, right after
  what it adds and what it costs you, before "Default".
- **In the price box of Dishes sold** (the Price button of a dish), a size whose price waits says it under
  its name and price, over the line of what the price leaves.
- **A size or an option nothing waits for is as it was**, and so is a dish or a group with none.
- **The box still holds the price the menu has today.** What you type and save rings from then on, and on
  the day the price that waits replaces it. To change the price that waits or take it out, go to "Start on
  a day" on the page of every price.
- **The editor says what waited when the menu was read**: as it opened, after Reload and after a Save, and
  what you did on "Start on a day". A price kept or taken back at another terminal meanwhile is said after
  Reload. Nothing comes or goes while you type.
- **Dishes sold asks the hub when you press Price**, after the manager's PIN where it asks for one, and
  opens the box once the hub has said what waits. The line is in the box from the start, and nothing moves
  when the menu is read. Where the hub does not answer, the box comes a moment later (two seconds at the
  most) and says nothing of what waits; a price can be typed and saved all the same.
- **The box of what a dish costs** (the Cost button) says nothing of it: no price is typed there.
- These pages only say it. **They change no price and nothing that waits.**
- A hub older than 12 December 2026 names no price in its list: no line, until the hub is updated.

## Changing what waits

You look the January raise over a week before it starts and one price is off. You fix that one, and the
rest keeps waiting.

- **One price.** In an open set every price is a row with a small pencil. Press it: a box says what the
  menu has now ("The menu has $9.95 now. From Friday, January 1, 2027:") and holds the price that waits.
  Type the new one and press **Change**. The list then says "$9.95 to $12.50", and a line at the bottom
  says "Chicken Wings, 6 pieces: $12.50 from Friday, January 1, 2027."
- **A price taken out.** **Take out**, in the same box, drops that one price from the set: it stays as the
  menu has it, and the rest starts on the day. A price typed back to what the menu has now is taken out
  the same way, because there is nothing left to change that day.
- **The day.** **Change the day**, between Print and Take back, opens the calendar on the day the set
  has. Pick another (tomorrow at the earliest, a year at the most) and every price of the set waits for
  that day. The list is in the order of the days again.
- **Who changed it** stands on the set's small line from then on, after who kept it: "Kept Dec 11 by Mike ·
  Changed today by Holly · 10 prices go up, 1 goes down". The paper says both too, and once the prices have
  started, "Prices that changed" says "Kept for this day by Mike on Dec 11, changed by Holly on Dec 20".
  The hub keeps every change with who made it and when, not only the last.
- **A set keeps one price at the least.** The only price of a set cannot be taken out (the box says so):
  take the set back.
- **A price for a dish that is not in the set** is typed on the page of every price and kept for the same
  day: the POS then offers to add it to the set ("Add to prices that wait" below).
- **A set that has started is not changed.** Its prices are on the menu: one of them is changed in its
  box, with Save. If its day came while the box was open, the screen says so and reads the list again.
- **Nothing is put on the menu by a change**, and nothing is sent anywhere. Until the day everything rings
  as it does now.
- While the box is open nothing in it moves as you type: the line under the price is there from the start,
  and says "Not a price" of what is none, with the frame in red and Change off.
- If the hub does not answer, the screen says whether the change may have been made all the same, and
  reads the list again. The hour of the manager's PIN running out asks for the PIN once and makes the same
  change. A hub older than this says "This hub cannot change prices that wait yet. Update the hub."
- Two people changing the same set at two terminals: the last change stands, and the dot on Read again
  tells the other.

## Prices that end by themselves

New Year's Eve has its own prices for two days. You keep them once, with the day they start and their last
day, and the morning after the last day the prices from before are back, with nobody touching it.

- **Keeping them.** On "Start on a day", pick the day they start, then press the button beside it, which
  says **No last day**: a calendar opens on the day they start. Pick the last day the prices are to ring
  (the day they start itself is allowed: prices for one day). The button then says "Until Fri, Jan 1,
  2027". **Keep for that day** keeps both, and the screen says "3 new prices wait for Thursday, December
  31. Their last day is Friday, January 1, 2027: after it the prices from before come back."
- **Changed your mind before keeping?** Press the button again: a box says the day and when the prices come
  back, with **No last day**, **Another day** and Cancel.
- **In the list** such a set says its last day under the day it starts: "Last day Friday, January 1, 2027:
  after it the prices from before come back". The paper says it too.
- **On the first day** the hub puts the new prices on the menu, as it does for any set, and at the same
  moment keeps **the prices the menu had just before**, to come back the day after the last day. They wait
  in the list like every set, under a heading of their own: "Prices come back Saturday, January 2, 2027",
  "They end the prices that started Thursday, December 31". Open it and every line says the price of
  those days and the price that comes back: "$12.95 to $9.95".
- **The morning after the last day**, as that day's service begins at 4, the prices from before are back,
  as one save. "Prices that changed" lists it: "Back after the prices that started on Dec 31: kept by Mike
  on Dec 11".
- **What comes back is what the menu had the morning the prices started**, not what it had the day you kept
  them. A price you saved by hand in between is the one that comes back.
- **Only what the start changed comes back.** A dish deleted before the first day, or a price the menu had
  already, was not changed and has nothing to come back.
- **The last day of a set that waits** can be given, moved or dropped: **Last day**, between "Change the
  day" and "Take back". A set with none opens the calendar; a set with one asks first (No last day, Another
  day). Dropped, the prices stay until you change them. Once the prices have started their last day is
  fixed: what you change from then on is the set that waits to bring the old prices back, which can also
  be told to bring them back now ("End holiday prices early").
- **The prices that come back can be changed like any set that waits.** "Change the day" moves the day they
  come back (a day later, and the holiday prices ring a day longer); a price in it can be typed over (the
  dish comes back at another price) or taken out (the dish keeps its holiday price). They have no last day
  of their own.
- **Take back, on the prices that come back, keeps the holiday prices.** The box says so before you
  confirm: "The 4 prices from before will not come back on Saturday, January 2, 2027. The menu keeps the
  prices it has now."
- **Take back, on prices that have not started**, takes back the whole thing: they neither start nor end.
- **"Change the day" of prices with a last day** offers days up to that last day. To move them past it,
  move the last day first.
- **A dish in such prices waits for one new price at a time**, as always: until its old price is back,
  another new price for it is refused, and the screen says what waits and for what day.
- **A price saved by hand during those days** rings from then on, and the price from before still replaces
  it the morning after the last day, as any price that waits does. The line beside its box says so.
- **A hub that was off** for the first day starts the prices when it is back on. Off for the whole stretch,
  it starts them and puts the old prices back one after the other, as two saves, before the first order.
- **A hub older than this** keeps the prices WITHOUT a last day and says nothing of it. The app does: a box
  headed "No last day was kept" says that they stay until you change them. Update the hub, then give them
  a last day with "Last day". **With two hubs, update both before you use a last day.**
- Nothing of this changes the menu on your website or a printed menu, and nothing is sent anywhere.

## Use holiday prices again

Valentine's Day comes round, and the prices are those of New Year's Eve. You do not type them again: you
open the stretch that ended, look at every price it would set, pick the new days, and keep it.

- **Where.** On "Start on a day", under the list of what waits, a part headed **Ended: keep again for new
  days** lists the prices you kept with a last day and whose days are over, the latest first. It is there
  once one stretch has ended; before that the screen is as it was.
- **Each one says its days and what it would do today**: "Ran Thursday, December 31, 2026 to Friday,
  January 1", and under it "Kept Dec 11, 2026 by Mike · If kept again: 3 prices go up".
- **Open it** and every price is listed as a set that waits lists them, the price the menu has **today**
  to the price of those days: "$9.95 to $12.95". They are read here, not changed.
- **Keep again**, the one button of an open stretch, opens a box with two buttons. **Pick the day** opens
  the calendar of the day the prices start (tomorrow to a year from today). The button under it says
  "For 2 days" until then: once the day is picked the last day is set as many days on as the stretch ran,
  and says "Until Mon, Feb 15". Press it for another last day or for **No last day**.
- **Keep** keeps them, as "Keep for that day" does: the box closes, the screen says "3 new prices wait for
  Sunday, February 14. Their last day is Monday, February 15: after it the prices from before come back.",
  and the set is in the list of what waits, open. **Nothing is kept before Keep**, and Cancel keeps
  nothing.
- **From there it is a set that waits like any other**: its day and its last day can be changed, a price in
  it typed over or taken out, the whole taken back, the paper printed. It starts and ends by itself as
  the first one did, and once its days are over it is listed first among what ended.
- **What is kept is exactly what the list shows.** The amounts are those of the stretch, to the cent. A
  price the menu has already (you made it the everyday price since) and a dish, a size or an option that
  is gone from the menu are not listed and not kept, and the stretch says so: "1 of its 3 prices is not
  listed: the menu has that price already, or what it was for is gone from the menu."
- **A stretch of which nothing is left** is still listed, saying "Nothing to keep again: the menu has
  these prices already, or what they were for is gone", and its button is off. So is a stretch whose
  prices you chose to keep (you took back the prices that were to come back).
- **If the menu was saved since the list was read**, here or at another terminal, nothing is kept: a box
  says so and the list is read again. Look at the prices, then keep them again. What you keep is never
  another price than the one you saw.
- **A dish still waits for one new price at a time.** If one of the prices waits already in another set,
  the hub keeps nothing and says which and for what day.
- **What is listed**: prices kept with a last day, that started, the morning after their last day. Not
  listed: prices kept with no last day (they did not end), the prices that came back, and anything taken
  back before it started. The latest 12 are listed.
- **A price saved at another terminal** while you look is a mark on **Read again**, as for the list of
  what waits: the list moves only when you press it.
- **A hub older than this** lists none, and the screen has no such part. Update the hub, then the apps.
- Nothing of this changes the menu on your website or a printed menu, and nothing is sent anywhere.

## A name for a holiday's prices

A stretch is known by its days, and "Ran Thursday, December 31, 2026 to Friday, January 1" takes a moment
to read as New Year's Eve. So prices can be kept under a name, and every list says it beside the days.

- **When you keep them.** In the box of the new prices, under the two buttons of the days and over "Keep
  for that day", is a box **Name (optional)**. Type "New Year's Eve", or leave it empty: nobody has to name
  anything. The name goes to the hub with the days when you press Keep, and the box is empty again.
- **Where it is said.** Before the days, in the heading of the set: "New Year's Eve · Starts Thursday,
  December 31". The prices that come back after its last day say it too ("New Year's Eve · Prices come
  back Saturday, January 2, 2027"), and so does the stretch once its days are over ("New Year's Eve · Ran
  Thursday, December 31, 2026 to Friday, January 1"). The paper of a set says it on a line of its own
  under the day, and "Prices that changed" says it on the save that started the prices and on the save
  that put the old ones back: "New Year's Eve · Kept for this day by Mike on Dec 11".
- **On a phone the name stands on a line of its own**, over the days, wherever the two do not fit one
  line: no day is broken in two for it. On a wider screen they share the line.
- **Name**, a button under an open set (after "Last day", before "Take back") and beside "Keep again"
  under a stretch that ended, opens a small box with the name the set has, to type over. **Save** names
  it, **No name** takes the name away, Cancel leaves it as it is. So the prices you kept before this, and
  the stretches that ended already, can be named now.
- **One name for a stretch.** The prices of the holiday and the prices that come back after it share the
  name: name either, and both say it.
- **Keep again takes the name along.** The box of "Keep again" has the same box, filled with the name of
  the stretch: keep it, type another ("Valentine's Day"), or empty it. The stretch that ran keeps its own
  name whatever you type there.
- **A name changes no price and no day.** It is a label for you. Nothing rings differently for it, the hub
  starts and ends the prices as it would without one, and it is on no bill, no kitchen ticket, no ordering
  screen and no guest display. Nothing of it is sent anywhere.
- **A name is a few words on one line**, 40 letters at the most: the box takes no more. Two sets may be
  called the same (last year's New Year's Eve and this year's).
- **A set named at another terminal** is a mark on **Read again**, as any change of the list is: the
  heading says the name when you press it.
- **A hub older than this** keeps the prices without the name, and a box says so: "3 new prices wait for
  Thursday, December 31, without the name: this hub cannot name prices yet. Update the hub, then name
  them here." Its **Name** button answers "This hub cannot name prices yet. Update the hub."

## End holiday prices early

The holiday prices were kept until Sunday, and on Friday night you want the everyday prices back. One press
ends the stretch, and the prices from before are on the menu at once.

- **Where.** On "Start on a day", open the set headed "Prices come back ...": it is there for as long as
  holiday prices run. Under it, where other sets have "Last day", is **End now**.
- **You see every price first.** The press opens a box that says what ends: "Restaurant Week ends now. The
  3 prices below are back on the menu at once, not on Monday, December 14. What is rung already keeps its
  price." Under that is every price that comes back, the price of those days to the price it comes back
  to: "$7.95 to $9.95". **Cancel** ends nothing. **End now** ends them.
- **What goes on the menu is exactly what the box listed, or nothing.** If the menu was saved or these
  prices were changed since the list was read, here or at another terminal, the hub ends nothing: a box
  says so and the list is read again. Look at the prices, then end them again.
- **Once they are ended** the screen says "Ended: the 3 prices from before are back on the menu.", the set
  is gone from what waits, and the stretch is listed at once under "Ended: keep again for new days", with
  the day you ended it as its last day. To have the holiday prices again, tomorrow or next year, press
  "Keep again" there.
- **It is one save, in the name of whoever pressed.** "Prices that changed" lists it and says so:
  "Restaurant Week · Ended early by Holly: back after the prices that started on Dec 10". The terminals
  take the new menu as they take every save.
- **What is rung already keeps its price**: an open check is not repriced. What is rung from then on has
  the price that came back.
- **Nothing ends by itself but on the last day you picked.** An early end is always somebody's press, behind
  the manager's PIN of the menu editor.
- **To end only some of the prices**, first take the others out of the set that comes back (press the
  price, then "Take out": that dish keeps its holiday price), then press End now. To bring a dish back at
  another price, type that price over there first. The box lists what is left.
- **With changes in the menu editor that are not saved**, End now ends nothing and a box says "Save your
  changes first": the end saves the menu at the hub, and your changes could not be saved after that. Go
  back and press Save, or keep the new prices for a day, then end.
- **After an end the menu editor reads the menu again**, so its price boxes hold the prices that came back.
- **Off where there is nothing to end**: under a set of which no price is left (the menu has the prices from
  before already) the button is off.
- **If the prices came back by themselves a moment before**, or somebody took them back or ended them at
  another terminal, the screen says so in the hub's words and reads the list again.
- **If the hub does not answer**, the screen says whether the prices may have been ended all the same, and
  reads the list so that nobody ends them a second time blindly.
- **A hub older than this** cannot do it, and the button answers "This hub cannot end prices early yet.
  Update the hub." **Update the hub before the apps, and with two hubs update both.**
- Nothing of this changes the menu on your website or a printed menu, and nothing is sent anywhere.

## Start prices early

The new prices were kept for the 31st, and you want them on the menu tonight. One press starts them, in
place of typing each price again.

- **Where.** On "Start on a day", open a set that waits for its first day (headed "Starts ..."). Under it,
  after "Last day", is **Start now**.
- **You see every price first.** The press opens a box that says what starts: "New Year's Eve starts now.
  The 3 prices below are on the menu at once, not on Thursday, December 31. What is rung already keeps its
  price." Under that is every price of the set, the price the menu has now to the new one: "$9.95 to
  $12.95". **Cancel** starts nothing. **Start now** starts them.
- **What goes on the menu is exactly what the box listed, or nothing.** If the menu was saved or these
  prices were changed since the list was read, here or at another terminal, the hub starts nothing: a box
  says so and the list is read again. Look at the prices, then start them again.
- **Once they are started** the screen says "Started: the 3 prices are on the menu now." and the set is
  gone from what waits. Nothing more happens on the day it was kept for.
- **A last day stays.** Prices kept with a last day keep it, and the box says so: "Their last day stays
  Friday, January 1, 2027: the prices from before come back the day after." From the press on, the prices
  from before wait in the list under "Prices come back", as they do when a stretch starts on its day. To
  have them back sooner, press "End now" there. A stretch that was started early is listed under "Ended:
  keep again for new days" once it is over, with the day you pressed as its first day.
- **Prices kept with no last day** stay until you change them, as they would from their day.
- **It is one save, in the name of whoever pressed.** "Prices that changed" lists it and says so: "New
  Year's Eve · Started early by Holly: kept on Dec 11 for a later day". The terminals take the new menu as
  they take every save.
- **What is rung already keeps its price**: an open check is not repriced. What is rung from then on has
  the new price.
- **Nothing starts by itself but on the day you picked.** An early start is always somebody's press, behind
  the manager's PIN of the menu editor.
- **To start only some of the prices**, first take the others out of the set (press the price, then "Take
  out": that dish keeps the price it has, and waits for nothing), then press Start now. The box lists what
  is left. To start a dish at another price, type that price over in the set first.
- **With changes in the menu editor that are not saved**, Start now starts nothing and a box says "Save
  your changes first": the start saves the menu at the hub, and your changes could not be saved after
  that. Go back and press Save, or keep the new prices for a day, then start.
- **After a start the menu editor reads the menu again**, so its price boxes hold the prices that started.
- **Off where there is nothing to start**: under a set of which no price is left (the menu has its prices
  already) the button is off. Take that set back.
- **Prices that come back have no Start now.** They end a stretch, and "End now" brings them back.
- **If the prices started by themselves a moment before**, or somebody took them back or started them at
  another terminal, the screen says so in the hub's words and reads the list again.
- **If the hub does not answer**, the screen says whether the prices may have been started all the same,
  and reads the list so that nobody starts them a second time blindly.
- **A hub older than this** cannot do it, and the button answers "This hub cannot start prices early yet.
  Update the hub." **Update the hub before the apps, and with two hubs update both.**
- Nothing of this changes the menu on your website or a printed menu, and nothing is sent anywhere.

## Add to prices that wait

You kept the New Year's Eve prices last week and forgot the egg roll. Type its new price and keep it for
the same day: the POS offers to put it with the others, in place of a second lot of prices for that day.

- **Where.** As always: on the page of every price, type the new price in its box, open "Start on a day",
  pick the day and press **Keep for that day**. If prices already wait for that day, a box comes before
  anything is kept.
- **The box says what waits and what each answer does**: "New Year's Eve already waits for Thursday,
  December 31: 3 prices, last day Friday, January 1, 2027. Added, the 2 new prices start and end with
  them: the prices from before come back Saturday, January 2, 2027. Kept apart, they wait on their own
  for the same day."
- **Add** puts the new prices with the ones that wait. They start with them and, where those have a last
  day, end with them. They are listed under the same name, and "Start now", "Take back", "Print" and
  "Change the day" under that set cover all of them.
- **Keep apart** keeps them as it always did: prices of their own for the same day, with the last day and
  the name you picked for them.
- **Cancel**, or a tap beside the box, keeps nothing. The new prices, the day and the name stay as you had
  them.
- **Nothing is put on the menu either way.** The prices wait, and until the day everything rings as it
  does now.
- **Added prices take the last day and the name of the ones they join.** If you picked a last day or typed
  a name for the new prices that is not theirs, the box says that it is not used.
- **Once they are added** the screen says "Added: 2 new prices wait with New Year's Eve for Thursday,
  December 31. Their last day is Friday, January 1, 2027: after it the prices from before come back." The
  set is open in the list with the new prices after its own, and its small line says who changed it and
  when. The boxes on the page of every price hold the menu's prices again.
- **An added price is like any other of the set** from then on: press it to change it or to take it out.
- **If prices were kept for that day more than once**, Add asks which ones the new prices join, and lists
  each with its name or who kept it, how many prices it has and its last day.
- **If those prices were changed meanwhile** (moved to another day or given another last day, here or at
  another terminal), nothing is added: a box says so and the list is read again. The new prices never end
  on a day the box did not say.
- **A dish that already has a price among them** is not added a second time, and the screen says which:
  press that price in the list to change it. A dish with a price that waits for another day is refused as
  it always was ("Good to know").
- **If the prices started meanwhile, or somebody took them back**, the screen says so in the hub's words
  and reads the list again. The new prices stay in their boxes.
- **If the menu was saved since you opened the editor**, nothing is added, as nothing is kept: go back,
  reload the menu and type the prices again.
- **Prices that come back after a stretch are not added to.** They are the hub's own list of what the menu
  had before, and no box comes for them.
- **If the hub does not answer**, the screen says whether the prices may have been added all the same, and
  reads the list so that nobody adds them a second time blindly.
- **A hub older than this** cannot add, and a box says "This hub cannot add to prices that wait yet.
  Update the hub, or keep the new prices apart: press Keep again, then "Keep apart"." **Update the hub
  before the apps, and with two hubs update both.**
- Nothing of this changes the menu on your website or a printed menu, and nothing is sent anywhere.

## The prices a menu has of its own

Lunch rings General Tso's at $9.95 where the dish sells for $13.95 (`menus.md`, "A price of its own on a
menu"). Those prices have their boxes on the page of every price too, and go up with a raise
(`prices-page.md`), so since 28 December 2026 they wait for a day like any other: a raise kept for January
1 leaves no menu at its old prices that morning.

- **They are kept with the rest.** Nothing is pressed for them: whatever stands in the boxes of the page
  when you press "Keep for that day" is kept, a menu's own prices among it.
- **In the list they stand under their menu**, "ON LUNCH", after the dishes and before the options, on the
  paper too. The heading of a set counts them with the others: "12 prices go up".
- **Everything on this page is for them as well.** One that waits is changed or taken out by pressing it (the
  box says whose it is, "General Tso's Chicken, Pint, on Lunch"); they have a last day and come back after
  it; they are started or ended early, kept again for new days, added to prices that wait, and taken back.
- **A size and Lunch's price for it are two prices.** Each waits for one new price at a time, so the size
  may wait for one while Lunch's waits for another, for the same day or not.
- **The first price a menu is given for a size cannot wait.** Until it has one, that menu charges the usual
  price and there is no price of its own to change on the day. Type it on the dish's own page and press
  Save. "Start on a day" does not count it among the new prices, and it stays in its box.
- **A price Lunch no longer has on the day is passed over.** If somebody empties its box and saves before
  that day, Lunch charges the usual price, and goes on doing so: the day gives it none back. The list
  leaves it out from then on.
- **A hub older than this** cannot keep them, and "Keep for that day" says "This hub cannot keep a menu's own
  prices for a day yet. Update the hub." Nothing is kept then, the other new prices neither: all of them stay
  in their boxes. Sizes and options alone are kept as before. **Update the hub before the apps, and with two
  hubs update both before you keep such prices**: a hub from before this would pass over them on the day.
- Nothing of this changes the menu on your website or a printed menu, and nothing is sent anywhere.

## On the day

- **A day starts when its service does, at 4:00 in the morning.** A check rung at 1:30 AM on New Year's
  night is still the day before and rings at the old prices.
- The hub puts the set's prices on the menu as **one save**, and the terminals take the new menu as they
  take every save. **What is rung already keeps its price**: an open check is not repriced.
- **"Prices that changed"** lists that save like any other, and says whose it was: "Kept for this day by
  Mike on Dec 11". It can be printed from there too, as "PRICES CHANGED".
- **A hub that was off that morning** starts the prices when it is back on. With two hubs, the one in
  charge starts them, once.
- A dish, a size or an option **deleted before the day** is passed over, and the rest of the set starts. So
  is a price a menu had of its own and has no more. A price the menu has already by then (it was typed and
  saved in the meantime) changes nothing.

## Good to know

- **A size or an option waits for one new price at a time.** Keeping a second new price for one that
  waits already is refused, and the screen says which and for what day: take the first set back, then
  keep the new prices. (A second raise would be reckoned from today's price, not from the one that waits.)
- **A price saved today for something that waits** is allowed: it rings from now on, and on the day the
  kept price replaces it. The list always shows the price the menu has now beside the one that waits.
- **The day must be after today.** Prices for today are saved with Save, and prices that wait already are
  started today with "Start now" ("Start prices early"). A day more than a year off is refused.
- **A kept price is the amount you saw**, to the cent, not a percent to work out on the day.
- **Only prices are kept**: what a size sells for, what a menu charges for it in place of that, and what an
  option adds. A name, a cost or a new dish is saved as always.
- **If the menu was saved at another terminal** since you opened the editor, the keep is refused and
  nothing is kept: go back, reload the menu and type the prices again.
- **The hour of the manager's PIN** running out while you keep asks for the PIN once and keeps the same
  prices.
- If the hub does not answer, the screen says whether the prices may have been kept all the same, and
  reads the list again so that they are not kept twice blindly.
- A hub older than this has the button, and the screen says "This hub cannot keep prices for a day yet.
  Update the hub."

## Not built

- **A filter** that lists only the prices that wait, and **a warning at Save** for a price typed over one
  that waits. The line at the box says it.
- **What waits on an ordering screen, a bill or the website.** Only the places where a manager types a
  price say it.
- **Changing what waits from a dish's own page or from Dishes sold.** It is changed on "Start on a day".
- **Adding a price from the list of what waits** (a button under a set): a price is added where new
  prices are kept, from the page of every price ("Add to prices that wait"). **Putting two sets for one
  day together** afterwards: take one back and keep its prices again, then add. **Adding to prices that
  come back.**
- **Undoing a change to what waits** with one press. Change it back by hand; the hub keeps what it was.
- **The list of every change to a set** on a screen. The set says the last one; the hub's table has all.
- **Starting or ending prices at an hour you set**, and **from a dish's own page**: they are started and
  ended on "Start on a day", when you press. **Undoing an early end with one press**: keep the stretch
  again, it is listed under what ended at once. An early start is undone with one press since 25 December
  2026: of prices with a last day, "End now" brings the prices from before back; of prices that stay,
  "Put prices back" under their save on "Prices that changed" does (`price-changes.md`, "Put the old
  prices back").
- **Prices that come back every year** by themselves, and **two stretches for one dish at once** (a second
  is kept once the first has ended).
- **Changing a price in the box** before keeping a stretch again: keep it, then change it in the list of
  what waits. **Stretches older than the latest 12**, and **prices kept with no last day** used again.
- **A name picked from the ones used before**, and **finding a set by its name**: the lists are short, and
  the name is read in them. **The name beside a price box** on the pages where a price is typed: the line
  there says the amount and the day. **Who named a set, and what it was called before**: the hub keeps the
  name a set has. **A name on anything a guest sees.**
- **A last day for the prices that come back.** They stay until you change them.
- **The first price a menu is given for a size** kept for a day, or one taken off again on a day: both are
  saved, on the dish's own page.
- **Anything but prices** kept for a day: a new dish, a name, what is sold out, the hours of a menu.
- **Telling anyone**: no e-mail or text on the day, and nothing to the website. The paper is yours to print.

## For developers

- **Name in code: prices ahead.** Rules with no database in `backend/src/pos/menu/ahead.py`: `day_asked`
  (after today's service day, within `MOST_DAYS`), `asked` (each price checked against the menu; one the
  menu has already is dropped; none left is `nothing_new`), `free_of` (one new price at a time:
  `already_waits`), `applied` (a copy of the menu with a set's prices on it; what is gone is passed over),
  `listed` (the sets as a screen and a paper say them, named and ordered as the menu is now, `was` = the
  menu's price now). `InMemory` keeps the sets of a hub with no database.
- **Migration 9**, `m009_prices_ahead.py`: the table `prices_ahead` (`id`, `starts_on`, `saved_at`,
  `saved_by`, `prices` as JSON `[{kind, id, price, names}]`, `started_at`, `started_save`, `back_at`,
  `back_by`) and a partial index of the sets that wait. A set is never deleted: taken back and started are
  marks on its row.
- **Migration 10**, `m010_prices_ahead_changes.py`: the column `changes` on `prices_ahead`, JSON, `[]` for
  a set nobody changed, else one entry a change, oldest first: `{at, by, day: {was, now}, prices: [{kind,
  id, was, now}]}`, each part only where it is another, `now` null for a price taken out. The code reads it
  with `row.get("changes")`: a standby the step has not reached lists its sets as unchanged.
- **The rule of a change** is `ahead.changed(kept, defs, today, day=, prices=)`: the day by `day_asked`; a
  price only for what the set has one for (`bad_price`), a price of none or the menu's own takes it out,
  one price must stay (`nothing_new`), a new price for what is gone from the menu is refused (it can be
  taken out). It answers the day, the prices and the entry to keep, or no entry where nothing is another:
  then nothing is written and the call answers as done. `MenuStore.ahead_change(set_id, by, change)` runs
  it with the set's row locked, as the start of a set holds it: a set is changed or started, never both
  (the menu's own lock is not taken, so a change does not wait for a save of the menu).
  `ahead_changed()` gives the last change of each set that started, by its save, for "Prices that
  changed".
- **Migration 11**, `m011_prices_ahead_last_day.py`: three columns on `prices_ahead`, all null for every
  set before it: `ends_on` (the last day of a set kept with one), `back_of` (on a set of prices that come
  back: the `id` of the set whose prices they end) and `back_from` (the day that set started). The code
  reads them with `row.get`, and a set with no last day is inserted with the statement it always was, so a
  standby the step has not reached keeps and lists plain sets.
- **The end is itself a set that waits.** `MenuStore.ahead_start`, in the transaction and under the lock
  in which it puts a set with `ends_on` on the menu, reads what the menu has for each price the start
  changes (`ahead.before(defs, prices)`: the menu's own, in the order kept, nothing for what is gone or
  already at that price) and inserts it as a row of its own: `starts_on` the day after the last, `saved_at`
  and `saved_by` those of the set it ends, `back_of`, `back_from`. From then on it is a set like any other:
  listed, held by `free_of`, changed, taken back, printed, and started by `_start_ahead` as a save. No
  second clock, and nothing that a set that waits could not do already. A start that changes nothing
  inserts nothing. In memory `InMemory.ahead_started(..., back=)` does the same, and `_start_ahead` loops
  on `ahead_due` so that a hub off for the whole stretch starts both in one look.
- **The rules of a last day** (`ahead.py`): `last_asked(text, first, today)` (a day on or after the first
  day and within `MOST_DAYS` of today, else `bad_day` with the words a screen shows), `Kept.last` and
  `Kept.back_from`, `changed(..., last=)` (a day, or `NO_LAST` = "none" to drop it; the entry it answers
  has `last: {was, now}`; `bad_day` for a first day past a last day that stays, for a last day before the
  day, and for any last day of prices that come back), `last_after(kept, entry)` for the row, and `listed`
  giving each set `last` and `back_from`. `MenuStore.ahead_backs()` maps the save of each back set that
  started to its `back_from`, for "Prices that changed" (`ahead_back_from` on a save). The paper of a back
  set is headed `BACK_TITLE` ("PRICES TO COME BACK") in `pos.printing.prices.ahead_paper`.
- **A menu's own prices** have no table and no step: a row of a set's `prices` says what it is the price of
  by `kind` and `id`, and `menu` is a third `kind` beside `size` and `option`, with the `id`
  "lunch:WINGS@WINGS:6pc", the dish's place on that menu (the entry) and the size. The three are named in
  `backend/src/pos/menu/priced.py` (`KINDS`, `own_key`), and its `Priced` reads what a menu has for a row
  (`has`; none for what is gone, and for a price that menu has no more of its own), whether it lists it, and
  what a sentence calls it ("Chicken Wings, 6 pieces, on Lunch"). Every rule above asks it, so all of them
  hold for the three alike: `asked` refuses a price of a menu that has none of its own for that size
  (`bad_price`), so the first one is a save's to make; `applied` writes the key of `Entry.price_overrides`,
  only where it is there; `before` keeps the one that menu had. `GET` says what the hub can keep a price of,
  `kinds`. A hub from before says none and refuses the third with `bad_price` ("neither a size nor an
  option"); one kept by the hub in charge is passed over by such a standby, should it take over.
- **The store** (`MenuStore`, `backend/src/pos/menu/store.py`): `ahead_keep`, `ahead_waiting`, `ahead_due`,
  `ahead_start`, `ahead_back`, `ahead_starts`. `ahead_start` starts **one** set in one transaction under
  the menu's lock: it reads the menu, applies the set, writes it as `_save` writes a save (so the audit
  log has its rows, in the name of whoever kept the set), and marks the row with the save it made. What
  reads a row into `Kept`, lists what waits and keeps the set a stretch leaves behind stands beside it in
  `backend/src/pos/menu/ahead_rows.py` (moved there on 24 December 2026 to keep the store's file under its
  1,500 lines): the store runs it inside its own transactions.
- **The start** is `MenuService._start_ahead`, called from `refresh` (the feed's loop calls it at most
  every 2 seconds): once the service day (`localtime.service_day_of`) is a set's day or later. A standby
  writes nothing. A set that cannot be put on the menu (`ahead.CannotStart`) is logged and tried again a
  minute later; the menu is sold from as it stands. `take_ahead_back` starts what is due first, so a set
  cannot be taken back at dawn of its day.
- **The calls** (`backend/src/pos/api/prices_ahead.py`, power `menu`): `GET /admin/menu/prices-ahead`
  answers `PricesAhead` (`{waiting, ran, revision, kinds}`: `ran` and `revision` since "Use holiday prices
  again", `kinds` since the prices a menu has of its own can wait); `POST` `{day, last, name, prices,
  revision}` (`last` and `name` may be left out) answers 201 `PricesKeptAhead`
  (`{kept, waiting}`), 422 `bad_day`, `bad_price`, `bad_name`, `nothing_new`, 409 `already_waits`, and 409 where
  `revision` is stale; `DELETE /admin/menu/prices-ahead/{id}` answers `PricesTakenBack`, 404
  `no_such_set`, 409 `started`; `POST /admin/menu/prices-ahead/print {id, printer}` answers 202
  `PricesAheadPrinted`, 409 `no_printer`, 404 `no_such_set`; `PUT /admin/menu/prices-ahead/{id}` `{day, last,
  prices: [{kind, id, price}]}` (each part may be left out, `price` null takes one out, `last` "none" drops
  the last day) answers
  `PricesAheadChanged` (`{changed, waiting}`), 422 `bad_day`, `bad_price`, `nothing_new`, 404
  `no_such_set`, 409 `started`: no word that was not there; `PUT /admin/menu/prices-ahead/{id}/name`
  `{name}` answers `PricesAheadNamed` (`{named, name, waiting, ran, revision}`), 422 `bad_name`, 404
  `no_such_set` ("A name" below). A set is `{id, day, saved_at, by, changed_at,
  changed_by, last, back_from, name, up, down, sizes, options}`, its lines shaped as a save's in "Prices
  that changed" with an `id` each, the size or the option as the menu engine names it. A menu's own price is
  a line of `sizes` with a `menu`, and is asked for as the kind `menu`.
- **"Prices that changed"**: `price_changes.saves(..., ahead=, changed=)` gives each save `ahead`, when the
  set it started was kept, or null, and `ahead_changed`, `ahead_changed_by` where that set was changed
  while it waited. The paper is `pos.printing.prices.ahead_paper`.
- **The app**: `lib/prices_ahead.dart` reads the answer and has the words of days (`startDayWords`,
  `startDayShort`, `firstStartDay`, `lastStartDay`: a device's day starts at 4 AM too). The calls are
  `PosApi.pricesAhead`, `keepPricesAhead` (sent once), `changePricesAhead` (sent once: of a change the hub
  took and did not answer, the screen says it may have been made, never that it was not), `takePricesBack`,
  `printPricesAhead` (`lib/api/menu.dart`). The screen is `lib/screens/prices_ahead_screen.dart`; a price
  is a row to press only where the hub named it (`PriceOfSize.id`), and the box of a price is `_PriceBox`. The page
  (`lib/screens/menu_prices.dart`) gives it the new prices of its boxes (`pricesToKeep`), puts the boxes
  back once they are kept (`pricesPutBack`) and counts the sets for the mark; the editor hands the page
  its session as an `AheadDoor` (`menu_editor/view.dart`).
- **A menu's own prices in the app**: `PriceToKeep.menu` is the third kind (`PriceToKeep.ofMenu`; its
  `menu` is only for the words that count it, `newPricesWords`), and `PriceOfSize.at` makes a line of the
  list one of the three, so whatever is sent back to the hub (a change, "Start now", "End now", "Keep
  again") names a line as what it is. `WaitingByName` has `menus` beside `sizes` and `options`: the line of
  that menu's price on the page of every price looks there, and `ItemEditor.ownWaits` is it, said under the
  box of the price in "On the menu". `PricesAhead.kinds` is what the hub said and `keepsMenus` asks it: with
  such a price among the new ones and a hub that does not say `menu`, Keep sends nothing and says
  `pricesAheadOldHubMenus`, before the box that offers to add.
- **What waits, beside each box** is the app's alone; the hub's list is what it was. The editor reads the
  list with the menu (`_readAhead` in `menu_editor/loading.dart`, beside `_readAim`) and holds it
  (`_ahead`); `PricesPage.waiting` is that list, and `PricesAheadScreen.onWaiting` hands the list back each
  time the hub said it, which the editor keeps (`PricesPage.onWaiting`). The page asks the hub for nothing
  itself. `waitingByName` (`lib/prices_ahead.dart`) gives the amount and the day by the id the list names,
  which is the menu's own id of the size or the option; the first listed where one is named twice (the hub
  refuses a second, `already_waits`). `waitsWords` and `waitCountWords` are the words. A row says them
  through `CostRow.waits` and a heading through `SizesPageState.headUnder` / `groupUnder`
  (`lib/screens/menu_costs.dart`): the page of every cost says neither.
- **What waits, where a price is typed** is the app's alone too. The editor hands its two pages what it
  holds (`_detail` in `menu_editor/detail.dart`: `ItemEditor.waits` is `waitingByName(_ahead).sizes`,
  `GroupEditor.waits` its `.options`), and each draws `waitsLine` (`menu_editor/leaves.dart`) keyed
  `<size id>/waits` or `<option id>/waits`: under the price box where the dish's page is 520 across or
  more, else a child of the size's `Wrap` after the price box; in an option's `Wrap` after its cost box.
  Neither page asks the hub. Dishes sold has no list to hand: `price()` in `lib/screens/aim_from_sold.dart`
  asks for it (`_waiting`, null where the hub refuses or does not answer) through `_behindPin(first:)`,
  which runs it with the session of the hour, after the PIN and before `showDialog`, each time the box is
  put up. `DishPriceDialog.waiting` is that list; the box says a size's words through the hooks `waits` and
  `waitsToCome` of `DishSizesBoxState` (`lib/screens/dish_sizes_box.dart`): `waitsToCome`
  (`waitingOfDish`, the sizes the list names by `<dish>:`) gives the rows drawn while the menu is read the
  same line, so the box has its height before the menu is there. `DishCostDialog` overrides neither.
- **A last day in the app**: `PricesAheadSet.last`, `.backFrom`, `.comesBack`; `WaitingFor.last`, `.back`
  (`WaitingFor.of(set, price)`), which `waitsWords` says; `PriceSave.aheadBackFrom`, which `savedByWords`
  says. The words and the two boxes of a last day are `lib/screens/prices_ahead_last.dart` (`askLastDay`,
  `pickLastDay`); the screen keeps the day picked in `_last`, sends it with `keepPricesAhead(last:)` and
  changes one with `changePricesAhead(last:)` (`noLastDay` drops it). What the screen says of a set's last
  day is what the hub's answer lists, never what was asked: a hub older than a last day ignores the word,
  so where a last day was asked for and the set that comes back has none, a box says so
  (`keptNoLastSaid`, `pricesAheadOldHubLast`).
- **Use holiday prices again** has no table, no step and no call of its own. `GET` answers, beside
  `waiting`, `ran`: the sets with `ends_on` that started and whose last day is before today's service day
  (`MenuStore.ahead_ran(today, most)`, `InMemory.ahead_ran`), the latest first, `ahead.RAN_MOST` = 12 at
  the most, said by `ahead.ran(sets, defs, locale)`: each as `listed` says a set that waits (so `was` is
  the menu's price now, and what is gone or at that price already is left out) plus `of`, how many prices
  the row has (`PricesThatRan`). And `revision`: the menu's revision the lines were said against, read
  with the menu in `MenuService.prices_ahead_read()`. Keeping one again is the `POST` there always was,
  with the lines as listed, the days picked and that `revision`: a menu saved since answers 409 and keeps
  nothing, so what is kept is what was shown; `asked`, `free_of`, `day_asked` and `last_asked` refuse what
  they refuse of any prices. The answers of `POST`, `PUT` and `DELETE` are as they were (no `ran`). A
  database the columns of migration 11 have not reached lists none. In the app `PricesThatRan`
  (`lib/prices_ahead.dart`: `of`, `gone`, `days`, `prices`) and `PricesAhead.ran`, `.revision`, read only
  where the answer has both (a hub from before has neither: no part on the screen); `PricesAhead.after`
  keeps what the list said ran across the answer of a write, which names none. The part, its words and its
  box are `lib/screens/prices_ahead_again.dart` (`PricesRanSection`, one more item of the screen's list
  where the hub listed a set; `askDaysAgain`, the box, which reuses `askLastDay` and `pickLastDay`); the
  screen's `_again` sends `keepPricesAhead` with `PricesThatRan.prices` and the list's `revision`, and on a
  stale menu reads the list again. `_keeping` holds for it too, with `_againing` naming the set whose
  button has the wheel. Nothing shifts: the part is there in the frame that first has the list, its rows
  are closed until pressed, the box's words do not change with what is picked and its two buttons are as
  wide as the box, and what another terminal did is the dot on Read again.
- **Migration 12**, `m012_prices_ahead_name.py`: the column `name` on `prices_ahead`, null on every set
  before it and on a set with none. The code reads it with `row.get("name")`, and a set with no name is
  inserted with the statement it always was (`name` is in the `INSERT` only where one was sent), so a
  standby the step has not reached keeps and lists its sets as before.
- **A name** is `ahead.name_asked(text)`: none for null; else `pos.words.one_line` of what was typed, none
  where that leaves nothing, and `bad_name` (422) for what is no text or runs past `ahead.MOST_NAME` = 40
  letters. `Kept.name`; `listed` says `name`, so `waiting`, `ran` and the paper do. `POST` takes `name`
  beside the days. `PUT /admin/menu/prices-ahead/{set_id}/name` with `{"name": ...}` (the key must be
  there; null or only room takes the name away) names a set that waits or one that started, never one
  taken back (404 `no_such_set`), for whoever holds `menu`; it answers `PricesAheadNamed`: `named`, `name`
  and what `GET` answers. `MenuStore.ahead_name(set_id, name)` locks the set's row and writes the name on
  it, on the set it is back of and on the sets that are back of it, in one statement: a stretch and its
  end are named together, and the end the hub keeps as a stretch starts takes the name the stretch has
  then (`ahead_start`). The call tells the feed `prices_ahead`. It takes no lock of the menu and no
  revision, as nothing of the menu is another for it, and it is no entry of `changes`: the hub keeps the
  name a set has, not the names it had. `MenuStore.ahead_names()` gives the name by the save a set started
  as, and `price_changes.saves(named=)` says it as `ahead_name` of that save. `ahead_paper`
  (`printing/prices.py`) starts its notes with the name alone on a line: the narrowest printer has 42
  columns, and the longest name fits.
- **A name in the app**: `PricesAheadSet.name` (empty for none), `nameTyped` (a name as the hub keeps it),
  `namedWords`, `pricesNameMost` (`lib/prices_ahead.dart`); `PriceSave.aheadName`, which `savedByWords`
  says first; `keepPricesAhead(name:)` and `namePricesAhead` (`lib/api/menu.dart`). The words, the box a
  name is typed in (`PricesNameField`, which takes `pricesNameMost` letters and no more) and the box that
  names a set (`askPricesName`) are `lib/screens/prices_ahead_name.dart`. That box comes up with the
  keyboard in it and the name it has picked whole, to type over: the selection is set on the controller as
  it is made, because a box that has the keyboard as it comes up is not told it was entered (the box of a
  waiting price is made the same way). The screen's `_rename` asks,
  sends and shows the hub's answer, with `_changing[id] = 'name'` turning the wheel on that button;
  `PricesRanSection` takes `onName` and `naming` for the stretches that ended, and its box of the days
  hands the name back with them (`DaysAgain.name`). What the screen says of a name is what the hub's
  answer lists, never what was typed: a hub from before names ignores the word on `POST`, so where a name
  was sent and the set that comes back has none, a box says so (`keptNoNameSaid`; with a last day lost as
  well, `pricesNameNotEither` after the words of that), and it has no `PUT .../name` (404 in no words of
  the hub's, or 405: `pricesNameOldHub`). Nothing shifts: the box of a name is in the box of the new prices
  from the start, as tall whatever stands in it, and takes no more letters than the hub does, so nothing
  is ever said under it; the words of the box that names a set do not change with what is typed. The
  heading of a set is `NamedHeading`: one line, `namedWords`, where the name and the days fit the width
  it is given (measured with a `TextPainter` in the heading's style at the device's size of type), else
  the name on a line of its own over the days, each under its own key (`prices-ahead-set-called:<id>`,
  `prices-ran-called:<id>`). So a set that is given a name it has no room for beside its days grows by a
  line, which is the answer to a press, as "Changed today by ..." is; and the row of buttons under an open
  set is one button longer, which on most screens is one row more.
- **End holiday prices early** has no table and no step: it is the start of the set that ends a stretch
  (`back_of`), at a press in place of on its day. `POST /admin/menu/prices-ahead/{set_id}/now` with
  `{revision, prices}`, both required, for whoever holds `menu`: `prices` is every line the screen showed
  of the set, `[{kind, id, price}]` as the list said them (at most 5,000), and `revision` the one the list
  said. It answers `PricesEndedNow`: `ended` and what `GET` answers afterwards. The rules are in
  `ahead.py`: `moves(defs, prices)` is what `applied` would make another on the menu as it stands, by what
  each is of, which is the lines `listed` shows of a set; `shown_of(prices)` reads what a screen says it
  showed (`bad_price` for what is no list, a line of neither a size nor an option, one with no price, one
  there twice); `ended(kept, defs, shown)` refuses a set that is no prices that come back (`not_running`,
  409: prices that have not started are taken back), one that would change nothing (`nothing_new`, 422),
  and raises `NotAsShown` where what was shown is not what would move, to the cent and to the last line.
  `MenuService.end_ahead` runs it through `MenuStore.ahead_now`, in ONE transaction under the menu's lock,
  as a start is: the set's row locked (404 `no_such_set` for one taken back or never kept, 409 `started`
  for one on the menu already), the menu's revision held against `revision` (`StaleMenu`), the rule, then
  the menu written as `_save` writes a save, IN THE NAME OF WHOEVER PRESSED (a start on its day is in the
  name of whoever kept the set), the row marked as started (`starts_on` the service day of the press,
  `started_at`, `started_save`) with one more entry of `changes`, `{at, by, day: {was, now}, early: true}`,
  and the stretch's `ends_on` set to that day where it was later (`LEAST`: a stretch whose end had been
  moved past its last day keeps the last day it had). `StaleMenu` and `NotAsShown` both answer 409 `stale`
  with the revision and no `message`, so a screen reads the list again; a menu the tables refuse answers
  409 `cannot_start` in words; a standby 503 `read_only`. Nothing is written on any refusal. The feed is
  told `prices_ahead`, and `menu` by the save. `ahead_ran` lists a stretch whose last day is today once
  its end has started, so it is under "Ended" at once and not the next morning; a stretch of one day that
  still runs is not listed. `price_changes.saves()` says `ahead_early` (from the last entry of `changes`)
  on the save, and `InMemory.ahead_now` does for a hub with no database what the store does.
- **An early end in the app**: `PricesAheadSet.shown` (every size and option the hub named, at the price
  it will have; `PricesThatRan.prices` is the same of a stretch that ran), `PosApi.endPricesNow`
  (`lib/api/menu.dart`, sent once: of an end the hub took and did not answer the screen says it may have
  been made), `PriceSave.aheadEarly`, which `savedByWords` says as "Ended early by ...". The words, the
  box (`askEndNow`, which lists `byCategory` and `byGroup` as the list does, scrolling between its words
  and its two buttons) and what each refusal is said as (`notEnded`, `endReadsAgain`) are
  `lib/screens/prices_ahead_end.dart`. The screen's `_endNow` asks `PricesAheadScreen.unsaved` first (the
  page hands it `catalog.dirty`: with a change nobody saved nothing is ended, since the end saves the menu
  at the hub and the editor's own save would then be refused as stale), says of a list with no `revision`
  that the hub is older, opens the box, sends `set.shown` with the list's `revision`, and shows the hub's
  answer, with `_changing[id] = 'now'` turning the wheel on that button. `PricesAhead.after` takes an
  answer that names what ran whole, so the next press goes with the revision the hub answered.
  `PricesAheadScreen.onEnded` tells the page (`PricesPage.onEnded`), and the editor reads the menu again
  with `_load()` where it holds nothing unsaved (`menu_editor/view.dart`). A hub from before answers 404
  in no words of its own, or 405: `pricesEndOldHub`. Nothing shifts: the button is there with the set (off
  where `shown` is empty), the wheel turns where its sign was, the words of the box do not change, and an
  end made at another terminal is the dot on Read again.
- **Start prices early** is the same press of the other kind of set, and has no table and no step either.
  `POST /admin/menu/prices-ahead/{set_id}/start` takes the body of `/now` (`StartNowIn`, `{revision,
  prices}`, both required) for whoever holds `menu`, and answers `PricesStartedNow`: `started` and what
  `GET` answers afterwards. The rule is `ahead.started_early(kept, defs, shown)`: a set of prices that
  come back is refused (`comes_back`, 409, a new word: such a set is started by ending its stretch), one
  that would change nothing is `nothing_new` (422), and what was shown must be what `moves` says, or
  `NotAsShown`. Both presses run through one helper of the service (`MenuService._ahead_now`, called by
  `end_ahead` and `start_ahead`) and one of each store: `MenuStore.ahead_now` and `InMemory.ahead_now`
  (called `ahead_end` while they only ended a stretch) start either kind of set at a press, with
  everything said of an end above
  (one transaction under the menu's lock, the revision held, the save in the name of whoever pressed,
  `starts_on` the service day of the press, the entry of `changes` with `early: true`, nothing written on
  a refusal, the same answers for each way of starting nothing). Of a set that waits for its first day
  and has a last day it also keeps the prices that come back, as the start on its day does
  (`_keep_end`, which `ahead_start` uses too): the prices the menu had just before, read ahead of the
  write, in a row with `back_of` the set, `back_from` THE DAY OF THE PRESS (the day the stretch really
  began), the day after the set's last day as its day, and the set's name and `saved_by`. The set's last
  day is not touched. In memory the service hands `ahead_now` a `before` that gives those prices.
  `price_changes.saves()` says `ahead_early` of such a save with no `ahead_back_from`. `/now` is as it
  was: its line in `routes.txt` did not change.
- **An early start in the app** adds no method to the screen: `_endNow` takes either kind of set, asks
  `PosApi.endPricesNow` or `PosApi.startPricesNow` (`lib/api/menu.dart`, sent once as well) by
  `set.comesBack`, and says everything in the `NowWords` of the set (`NowWords.end`, `NowWords.start`:
  the button, the heading of the box and of a refusal, what the box says over the prices, what is said
  once done, and the words of a stale list, an older hub, an answer that never came, a hub that was never
  reached and an editor with changes nobody saved). The box is the one of "End now" (`askEndNow`, keys
  `prices-end-*`) with the words of the set, and `notEnded` takes the words to say a refusal in. The
  button is `prices-ahead-start:<id>`, after "Last day" under a set with no `backFrom`, off where `shown`
  is empty or the set is being changed or taken back, with the wheel of `_changing[id] = 'now'`.
  `savedByWords` says a save with `aheadEarly` and no `aheadBackFrom` as "Started early by ...: kept ...
  for a later day". The row of buttons under such a set is one button longer, which on a narrow screen
  is one row more: it is laid out with the set, and nothing moves for it afterwards.
- **Nothing shifts** (`nothing-shifts.md`): the box at the top keeps the room of both of its wordings,
  the day's button is as wide whatever day it says, the button of the last day is as wide whatever it says
  and is there from the start (off until a day is picked), the two share a row from 460 across and stand
  one under the other below that with Keep under both, the mark is a `Badge` over the button's icon, and news
  from the feed is a dot on Read again: the hub tells `prices_ahead` when a set is kept, changed or taken
  back (`hub.feed.changed`, in the calls; the menu did not change, so `menu` is not told and no screen reads
  the menu again), and `menu` when one starts, on its day or at a press. The box of a price has the line under it from the start
  (`helperText: ' '`, "Under a box"), and while the hub is asked for a change a wheel turns where the pencil
  or the button's sign was. The first change to a
  set adds "Changed today by ..." to its small line, which on a narrow phone can take a row more: that is
  the answer to a press, as a row taken out is. The line beside a box is there when the page is drawn or
  not at all: the editor has the list before it shows the menu, so no room is kept for it in the rows that
  have none, and it changes only with a press (Reload, Save, what was done on "Start on a day"). The
  editor follows no feed for it. A dish's own page and an option group's page are drawn from that same
  list, so their lines are there with the page too. The box of Dishes sold has no list when it is pressed,
  and a line that came with the hub's answer would push the box's rows down: so the list is asked for
  BEFORE the box is put up, and the box is drawn with it. The cost of that is the box coming later where
  the hub is slow, never anything moving in it.

- **Add to prices that wait** has no table and no step: `POST /admin/menu/prices-ahead/{set_id}/prices`
  takes `AddAheadIn` (`{revision, day, last, prices}`; `revision`, `day` and `prices` required, `last`
  null for a set with none) for whoever holds `menu`, and answers `PricesAddedAhead`: `added`, the set as
  it is listed now, and `waiting`. The rule is `ahead.added(kept, rows, waiting, defs, today, day=,
  last=)`: a set of prices that come back is refused (`comes_back`); `day` and `last` must be the set's own
  as text, or the call is refused as `changed` (409, the word the time clock has for the same thing: what
  was shown is no longer what is kept); a price the set has already is `already_waits` with words that
  say to press it in the list; the rest is held against every other set that waits with `free_of`, as a
  keep is. `rows` come from `ahead.asked`, so a price that is none is `bad_price` and one the menu has
  already is dropped (`nothing_new` where none is left). It answers the set's prices with the new ones
  after them and the entry for the row's `changes` (`{prices: [{kind, id, was: null, now}]}`), so the list
  says who changed the set last. `MenuStore.ahead_add(set_id, by, add, expect)` runs it in one transaction
  under the menu's lock (`pg_advisory_xact_lock(7032)`, taken first, as a keep takes it: what is held
  against the other sets must still hold when the row is written) with the set's row locked (a set is
  added to or started, never both), says `unknown` and `started` before it holds the revision (a set that
  started this morning moved the menu itself, and is said as started, not as a stale menu), and raises
  `StaleMenu` where the menu was saved since `expect`. `InMemory.ahead_add` does the same for a hub with
  no database, and `MenuService.add_ahead` runs either. The menu is not written, no audit row is made, and
  the feed says `prices_ahead`. In the app: `PosApi.addPricesAhead` (`lib/api/menu.dart`, sent once: of an
  add the hub took and did not answer the screen says it may have been made); the words, the two boxes
  (`askWhereToKeep`: an `AlertDialog` with "Keep apart", "Cancel" and "Add", then a `SimpleDialog` where
  `waitingFor` finds more than one set for the day) and what each refusal is said as (`notAdded`,
  `addReadsAgain`) are `lib/screens/prices_ahead_add.dart`. The screen's `_keep` asks `askWhereToKeep`
  before anything is sent; with nothing waiting for the day it answers "apart" without a box, so a keep is
  what it always was. An add sends the set's `day` and `last` as the box said them with the editor's
  `revision`, shows the hub's answer with that set open, and clears the boxes as a keep does
  (`onKept`). A hub from before answers 404 in no words of its own: `pricesAddOldHub`. Nothing shifts:
  the box is somebody's press, Keep turns its wheel where its sign was, and nothing in the list moves
  before the hub answers.

## What is tested

`backend/tests/menu/test_prices_ahead.py`: the rules (the day, each price against the menu, one new price
at a time, what a start does to a copy of the menu, the list as the menu names things now).
`backend/tests/menu/test_prices_ahead_api.py`: the four calls, who may ask, each refusal with its word, that
an order rings the old price before the day and the new one from 4:00 AM of it, that what is rung keeps
its price, a hub that was off, each set on its own day, a size gone by the day, nothing started twice, a
start that fails and is tried again, a set taken back and one that started already, a standby, the paper
row by row, and against PostgreSQL: a set started as a save of the menu, two sets as two saves, two hubs
that look at once, a standby, a menu table that refuses, and "Prices that changed" saying when the prices
were kept. `backend/tests/migrations/test_m009_prices_ahead.py`: migration 9 on a hub at the step before,
a second time, on one from before the migrations, on a database that has the table and no record of the
step, a menu the step has not reached, and a database that takes no writes. The contract tests hold the
four answers and the five new words.
Changing what waits: `test_prices_ahead.py` has the rule (each price against the set, taken out, the
menu's own price, the last price, what is gone from the menu, the day, a change that changes nothing) and
`test_prices_ahead_api.py` the call (who may ask, each refusal, a set that started or was taken back, a
standby, the list and the paper saying who changed it, the day's order, two changes one after the other,
and against PostgreSQL every change kept on the row and "Prices that changed" saying who changed it last).
`backend/tests/migrations/test_m010_prices_ahead_changes.py`: migration 10 as migration 9 is tested, and a
set kept before the step read as unchanged. `apps/pos_app/test/prices_ahead_change_test.dart`: what is
read of a changed set; the row and its pencil; the box (what it says, what is sent, Take out, the menu's
own price, what is no price, Enter, Cancel, the only price of a set); each answer of the hub (a refusal,
a set that started or is gone, an older hub, no answer, an answer that never comes, the PIN asked once);
nothing moving while the hub is asked; Change the day; small phones, large type and the keyboard up; a
set changed at another terminal as a mark; and the line of "Prices that changed".
`apps/pos_app/test/prices_waiting_test.dart`: what is read of the list for a box (each name, a size and an
option called alike, a price the hub did not name, one named twice) and the words; the line beside a box
on a desk and on phones up to the largest type, whole and where it stands; a row and a heading with
nothing that waits exactly as they were; the heading's line and that it takes none of the name's room;
nothing moving while a price is typed; nothing read by itself when another terminal keeps a price; the
list read once with the menu, before the menu is shown, and never by the page; an older hub, a hub that
does not answer and one that names no price; Reload and Save reading again; and the page saying what was
kept, changed or taken back on "Start on a day".
`apps/pos_app/test/prices_waiting_pages_test.dart`: the sizes of one dish the list names; on a dish's own
page the line of the size that waits and of no other, where it stands on a desk (close under the price
box, the switch on the line of the boxes) and on phones (after the price box, before the switch), whole
up to the largest type, a dish with nothing waiting exactly as it was, nothing moving while a price is
typed, nothing read by itself, Reload and Save, the page from its first frame on a phone, a set taken back
on "Start on a day", an older hub, one that names no price and one that does not answer; on an option
group's page the line in the option's own row after what it adds and costs and before Default, the rows
under it lower by what its row grew and a group with none exactly as it was; in the price box of Dishes
sold the line over what the price leaves, the list asked for at the press before the box and before the
menu, the box standing as it stood once the menu is read (two sizes, one size, phones, large type), behind
the PIN with the session it bought, the box that comes again, every hub that says nothing leaving the box
as it was with a price still saved, and the cost box saying and asking nothing.
Prices that end by themselves: `backend/tests/menu/test_prices_ahead_last_day.py` has the rules (the last
day, what comes back and that a start and its end leave the menu as it was, a last day given, moved and
dropped, a set not moved past its last day, prices that come back having none), a hub in memory (the
start and the end at 4:00 AM of their days, what the menu had at the start coming back, the end replacing
whatever the menu has then, taken back before and during the stretch, a hub off for the whole stretch, a
start that changes nothing, a size held until the end has run), the two papers line by line and no wider
than the narrowest printer, the save that put prices back, and against PostgreSQL: the rows of a stretch
and of its end, a hub that was off, the menu read under its lock, a last day changed in the row, a menu
table that refuses keeping no end, and two hubs that look at once keeping one end.
`backend/tests/migrations/test_m011_prices_ahead_last_day.py`: migration 11 as migrations 9 and 10 are
tested, and a table the step has not reached still taking a plain set.
`apps/pos_app/test/prices_ahead_last_day_test.dart`: what is read of the list and of a save; every wording;
the button of the last day (off until a day is picked, its calendar, the day they start as the last, the
box of a day that is picked, what is sent with and without one, the first day picked up to the last,
nothing moving on a desk and on phones, the hub's refusal, a hub older than this said in a box); a stretch
and the prices that come back in the list; "Last day" under a set (given, moved, dropped, the same day,
each answer of the hub, the wheel while it is asked, an older hub, the PIN asked once); "Change the day"
beside a last day and of prices that come back; taking those back; small phones up to the largest type; a
last day changed at another terminal as a mark; the line beside a price box; and the line of "Prices that
changed".
Use holiday prices again: `backend/tests/menu/test_prices_ran.py` has the rule (a stretch said like a set
that waits with how many prices it had, what is gone or at that price already left out and still counted,
one of which nothing is left, the order, the latest twelve), a hub in memory (listed from the day after
its last day and not before, said against the menu of now with a price typed by hand since, never prices
that stayed, came back or were taken back, a stretch whose end was taken back, a hub off for the whole
stretch, reading that tells no screen anything, kept again by the call that keeps any prices and running
on its own days, kept for good or for one night, a menu that moved since refused, its dishes held until
it has run, days that will not do), and against PostgreSQL: the rows read and a stretch kept again as a
row of its own, the stale menu, only what started and is over read the latest first, and a table or
columns the steps have not reached. `apps/pos_app/test/prices_ahead_again_test.dart`: what is read (a hub
from before, an answer with no revision, the answer of a write keeping what ran, the days a stretch ran
across a change of the clocks, the lines to keep); the words; the part under what waits (with the list in
one frame, none on a hub that lists none, a row opened to read-only prices, what is not listed said, no
Keep again where nothing is left, open across scrolling); Keep again (the box, exactly the lines shown
sent with the days and the list's revision, one night, another last day that follows the first, a stretch
too long to end among the days that can be picked, a read of the list that was out, no last day, Cancel,
nothing moving in the box on three screens, the wheel on that one button, prices typed in the boxes still
kept with their own revision); what the hub refuses (a stale menu read again, what waits
already, a day that will not do, no answer, an answer that never comes, the PIN asked once); what ran
after a set was taken back or changed; a mark on Read again for what another terminal did; and small
phones up to the largest type.
A name for a holiday's prices: `backend/tests/menu/test_prices_ahead_name.py` has the rule (one line,
nothing typed, 40 letters as it is kept, what is no text, what cannot be printed), a hub in memory (a set
with its name and one without, what comes back called what the stretch is called, either of the two named
naming both, no price and no day another, a set taken back or never kept), the calls (kept with a name
beside one with none, a name too long or no text refused with nothing kept, the prices ringing as they
would, a set named, named another way and left with none, the name it has asked for again, who may ask,
a stretch named by the prices that come back after it, a stretch whose days are over named, one kept
again under the name sent with it), the paper line by line and no wider than the narrowest printer, the
save that says the name, and against PostgreSQL: the name in the row, a stretch and its end named
together and no other set, a stretch that is over, the saves, a set taken back, and a database that takes
no writes. `backend/tests/migrations/test_m012_prices_ahead_name.py`: migration 12 as the ones before it,
what the build before keeps read with no name and named afterwards, and a table the step has not reached
read with no name anywhere. `apps/pos_app/test/prices_ahead_name_test.dart`: what is read of the list and
of a save; the words; the box of a name beside the days (off with no new price, what is sent with a name,
with none and with only blanks, with a last day, 40 letters and no more, nothing moving while one is typed
on a desk and on phones, off while the hub is asked, the hub's refusal, and a hub older than this said in
a box, alone or with a last day it did not keep either); the name in the list (before the day, on the
prices that come back, on the line of the day and as tall where it fits, over the day where it does not
with the day said as a set with no name says it, the fit reckoned in the heading's type at the device's
size, a set with no name headed with its days alone where they take two lines, the longest name on small
phones); "Name" under a set (the box and what it says, the keyboard in it and the name picked whole,
named, named another way, "No name", a name typed away, Cancel and Enter, what is said being the name the
hub kept, the wheel while the hub is asked with nothing moving, a read of the list that was out
meanwhile, each answer of the hub, a set taken back meanwhile, an older hub answering 404 or 405, no
answer, the PIN asked once or not given); a stretch whose days are over named, the wheel under that
stretch alone, and "Name" off while prices are kept again; Keep again with the name of the stretch,
another, or none; a name given at another terminal as a mark; the line of "Prices that changed"; and the
box that names a set on three screens.
End holiday prices early: `backend/tests/menu/test_prices_ahead_now.py` has the rules (what a set would
make another on the menu as it stands, what a screen says it showed read strictly, prices that come back
started where they are what was shown, one line or one cent off refused, held against the menu of now,
prices that have not started and prices that would change nothing refused), a hub in memory (the prices
from before ringing at once and what is rung keeping its price, nothing more happening on the day they
were to come back, the last day being the service day of the press also in the small hours, a stretch
ended on its last day listed at once, one whose end was moved on keeping its last day, a price typed
since replaced, the name, its dishes free to be kept again, a menu saved or a set changed since ending
nothing, each refusal with its word, who may ask, a standby, a menu that would not take the prices, the
stretch of another holiday left alone), the save that says it was early and no other save saying so, and
against PostgreSQL: the save in the name of whoever pressed with its audit rows, the marks on both rows,
what is not as shown or against another menu writing nothing, the sets told apart, a stretch ended today
read as one that ran, a constraint that refuses, a database that takes no writes and a table the steps
have not reached. `apps/pos_app/test/prices_ahead_end_test.dart`: what is read and said (the lines a set
showed, the words of the box and of the screen, each refusal's words, when the list is read again, the
save of an early end); the button (under prices that come back where "Last day" stands for other sets,
off with nothing to end and while the set is taken back); the box (every price under its heading before
the hub is asked for anything, Cancel and a tap beside it, forty prices scrolling over buttons that stay
put on a desk and on two phones); an end (the revision and every line sent once, the stretch among what
ended, the next end going with the revision the hub answered, the wheel with nothing moving, a read of
the list that was out meanwhile); what is not ended (a menu saved since, a price changed at another
terminal, prices that came back or were taken back meanwhile, each word of the hub, a hub from before
answering 404 or 405 or listing no revision, no answer, a standby, an answer that never comes, the PIN
asked once or not given); the editor behind (nothing ended over a change nobody saved, which stays typed,
and the menu read again after an end); an end made here or at another terminal against the mark on Read
again; and the line of "Prices that changed".
Start prices early: `backend/tests/menu/test_prices_ahead_start.py` has the rule (prices that wait for
their first day started where they are what was shown, one line or one cent off refused, held against the
menu of now, prices that come back and prices that would change nothing refused), the sets of a hub with
no database (a set started at a press with its entry of changes, a stretch leaving the prices that come
back behind with the day of the press, the name and who kept it, those prices read before the menu is
written, none kept for prices that stay or for an end, a refused write leaving everything), a hub in
memory (the new prices ringing at once and what is rung keeping its price, nothing more happening on the
day they were kept for, a stretch keeping its last day and its prices coming back by themselves after it,
then listed as one that ran from the day of the press, a stretch started and then ended at a press, the
small hours, a price typed since replaced and what comes back being the menu at the press, its dishes
free to be kept again, a menu saved or a set changed since starting nothing, each refusal with its word,
a second press, a set the day started meanwhile, who may ask, a standby, a menu that would not take the
prices, other sets left alone, and `/now` still refusing a set that has not started), the save that says
it was early, and against PostgreSQL: the save in the name of whoever pressed with its audit rows and the
row's marks, the prices that come back kept in the same transaction, a stretch started and ended at a
press, what is not as shown or against another menu writing nothing, the sets told apart, a constraint
that refuses with everything undone, and a database that takes no writes.
`apps/pos_app/test/prices_ahead_start_test.dart`: what is read and said (the words of each press by its
set, the lines a set showed, the words of the box with and without a last day, each refusal's words, the
save of an early start); the button (after "Last day" under prices that wait for their first day, with
or without a last day, and not under prices that come back; off with nothing to start, while the set is
taken back or changed; the row of buttons on a desk and two phones); the box (every price under its
heading before the hub is asked for anything, Cancel and a tap beside it, forty prices scrolling over
buttons that stay put); a start (the revision and every line sent once to the call that starts and never
to the one that ends, the prices that come back listed in its place, a stretch started and then ended at
a press, the next start going with the revision the hub answered, the wheel with nothing moving, a read
of the list that was out meanwhile); what is not started (a menu saved since, a price changed at another
terminal, prices that started or were taken back meanwhile, each word of the hub, a hub from before
answering 404 or 405 or listing no revision, no answer, a standby, an answer that never comes, the PIN
asked once or not given); the editor behind (nothing started over a change nobody saved, which stays
typed, and the menu read again after a start); and a start made here or at another terminal against the
mark on Read again. `test/failback_test.dart` sends both presses to a hub that is slow: neither is sent
to the standby.
Add to prices that wait: `backend/tests/menu/test_prices_ahead_add.py` has the rule (new prices after the
ones a set has, with the entry the row keeps; a set with a last day; prices that come back refused before
anything else; days that are not the ones shown, in eight shapes; a price the set has and one that waits
elsewhere, each with its words; the days held before the prices; the set not held against itself), the
sets of a hub with no database (who added and when, everything else of the set as kept, what the rule is
handed, a refusal leaving the set, a set that started, was taken back or never was), a hub in memory (the
answer and the list, the menu ringing as it did and no screen told of a save, the added prices starting
with the set and ending with its stretch, changed, taken out and started like any other, added to twice,
a price the menu has left out, a set moved or given a last day since, prices that come back, a price that
waits here or elsewhere, a menu saved since, a set that started said before a menu that moved, a body
with a part missing, a last day left out, who may ask, a standby, other sets left alone), and against
PostgreSQL: the row and its entry with nothing of the menu or its log written, the stretch, each refusal
writing nothing, the sets told apart, only that set's row another, the add waiting for the menu's lock
and for the set's row, and a database that takes no writes.
`apps/pos_app/test/prices_ahead_add_test.dart`: which sets new prices could join; every sentence of the
box (a name, a last day, one price or several, what goes unused, several sets) and of what is said once
they are added; each refusal's words and whether the list is read again; the box at Keep (what it says
and its three buttons before anything is asked of the hub, Cancel and a tap beside it, Add sending the
set's days as shown and listing the prices with the set while nothing over the list moves, Keep apart
keeping as always, a last day and a name that go unused, prices with no last day, no box where nothing
waits for the day, several sets and the box that asks which, the wheel while the hub is asked); what is
not added (days changed at another terminal, a price that waits already, prices that started or were
taken back, a menu saved since, the hub's other words, a hub from before, no answer, a hub that is down,
the PIN asked once or not given); phones and large type; and from the page of every price.
`test/failback_test.dart` sends the add to a hub that is slow: it is not sent to the standby.
`apps/pos_app/test/prices_ahead_test.dart`: the answer read; the words of days; which boxes hold a new
price and how they are put back; the screen (what waits, opening a set, nothing waiting, an older hub, a
hub that does not answer, the hour over); Keep (what is sent, the day's limits, what the hub refuses, a
stale menu, an answer that never comes, the PIN asked once); Take back and Print; nothing moving while the
hub is asked; small phones and large type; a set kept at another terminal as a mark; the button and its
mark on the page of every price; and the line of "Prices that changed".
The prices a menu has of its own: `backend/tests/menu/test_own_prices.py` has them kept, held against the
menu, started, passed over, brought back, changed, taken out and added by the same rules, a size and its
price on Lunch waiting apart, the words of each refusal, a hub in memory that rings the new price from
Lunch's tab alone from its day, and against PostgreSQL one raise of both kinds started as one save.
`apps/pos_app/test/own_prices_ahead_test.dart`: which of them are kept and how they are put back in their
boxes; what is read and what is sent; three kinds of older hub, asked for nothing; the list, the box of one
that waits, "Start now", "End now" and "Keep again" with them; and what is said beside each box and under the
one on the dish's own page.
