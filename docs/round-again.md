# The same round again

"Same again, please." Two Tsingtaos, a Mai Tai with light ice and a Coke, each for the guest who had it. Rung in
by hand that is four dishes, their seats and a note. The check's **Fire** button has the round ready.

Since January 2027 (the Toast comparison, "Repeat a round"). Nothing to turn on, and it works with a hub that is
not updated yet; the hub's part is how the bar's ticket reads (below).

## Having it again

On a table's check or a bar tab:

1. Tap **Fire**. The last line of its menu is **Same round again**, with the drinks the check had last under
   it: "2 × Tsingtao, Mai Tai, Coke".
2. Tap that line. The drinks come up as they went to the bar, whose seat each is for under its name, the last
   round at the top and **picked already**.
3. Tap **Add 4 and fire**. All four are on the check, and on their way to the bar. Or tap **Add 4**: they
   wait on the check like any dish just rung in, until the next fire.

Where it is not quite the same:

- **One more of a drink**: tap it. **One fewer**: tap its minus. At none it is not picked.
- **Only the Coke**: **Put back** beside the time takes the whole round off; then tap the Coke.
- **An earlier round**: every round of the check is on the list, each with when it went ("Sent 20:25, 12 min
  ago"). A tap on a drink picks it with as many as were sent, and **Pick all** picks the whole round.
- **A drink that is sold out** is crossed out with its **86**, and is not picked. The rest of the round is had
  without it. Of a bottle with a number left (`eighty-six.md`) the hub sells no more than there are: it says
  "Only 1 Tsingtao left.", and the other drinks go on the check.

The buttons say how many drinks are picked. Where other dishes wait in the same course, a fire sends those too,
as it always does, and the button says it first: **Add 4 and fire all 6**. Dishes on hold stay back (`hold.md`).

**The bar's ticket** reads like the first round's: the drinks, their seats and their notes, under the table or the
name on the tab. Nothing on it says `CHG`, for nothing changed (`printing.md`, "A change, and a dish that only
came late"). A hub from before that puts `CHG` before every drink of a second round.

The line is on the menu once a drink went out to the check. A check that is closed has none, and neither has
a to-go order. Closed at another screen while the list is up, the check takes the round all the same, like any
dish that lands on it: the bar gets its ticket, the hub opens the check again, and the screen says so
(`outbox.md`, "A check that opened again").

Food is in no round. Another egg roll is one more on its own line (`voids.md`, "More of a sent dish").

## What is a drink, and what is a round

- **A drink** is every dish the menu taxes as alcohol, and every dish of a menu that is mostly such dishes. So
  the Coke on the Drinks menu is one, and the same Coke rung from the Food menu too. Nothing is marked by hand.
- **A round** is what went to the bar together: the drinks sent with one tap, and with them the ones sent up to
  five minutes apart from it, for a table that does not choose all at once. The same drink for the same seat once
  more is the next round, however soon: four shots and then four more are two rounds of four, not one of eight.
- **Not in a round**: a drink that was voided, one that moved to another check, one that is not sent yet, and
  one from the old DOS POS that matches nothing on the menu (`old-pos-orders.md`).

## What comes along

Each drink is rung in as a new dish, as if the server had tapped it out of the menu:

- **The same** size, choices and note, for the same seat, in the same course, and on the same checks of a table
  that is split (`split.md`).
- **By whoever is signed in now**, not by who rang the first one in.
- **At the price the menu has now.** A bottle whose price was typed in (`off-menu-dish.md`) is had again at the
  price typed.
- **Without** the comp, the discount, the points or the hold of the first one: those were for that drink.

A tab that has sat down is a table's check, and its drinks came with no course. Had again, each goes to the
course the menu serves it in, or else to the starred one (`own-course.md`); never to the course that happens
to be picked for the next dish.

## With no hub answering

It works the same: what is rung in and fired waits on the device and goes when a hub is back
(`through-an-outage.md`). The round just sent is at once the last one on the menu.

A device that was started again during the outage knows the drinks from its own copy of the menu. Where no menu
was ever read, only what was taxed as alcohol is known for a drink, and a Coke is left out.

## Not built

- A round from the list of checks, without opening the tab.
- A round of one table sent to another, or put on the house. Ring it in, then move it (`moves.md`) or comp it.
- Food in a round.

## For developers

- **What a round is** is in `apps/pos_app/lib/rounds.dart`, which draws nothing: `drinksOf`, `soldOutOf` and
  `courseOf` read the menus, `roundsOf` sorts a check's lines into rounds, `RoundDrink.again` spreads a number
  over the lines it came from. Beers rung in one by one are rung in one by one again, so that a split by dish
  still has them apart.
- **The list** is `RoundSheet` (`lib/screens/round_sheet.dart`). It pops a `RoundAgain` and sends nothing.
  Whatever is picked, nothing on it moves: each button has the room of the longest it may say (`_Steady`), and
  whether the two stand side by side is settled as the list opens.
- **The operations** are made by `_OrderRounds` (`lib/screens/order/rounds.dart`): one `add_line` for each line,
  then one `fire` for each course they go in (`*` where the check has no courses), in one batch. The hub knows
  nothing of rounds. A drink it will not sell any more is refused by itself, and the rest of the batch stands.
- **Two fires are one tap.** The first ends every hold on the check, so a dish on hold in the course of the
  second is put on hold again between them (`hold.md`): it stays back, as the button said.
- **The menus** are the ones the app holds (`menusHeld`). They are asked for again as the Fire menu opens,
  behind the tap: a phone on its Check tab has no menu up that would, and a beer may have run out since.
- Tests: `test/rounds_test.dart` (what a round is), `test/round_again_test.dart` (the screen and what it
  sends); the list stands in `test/every_look.dart` with the most it can say.
