# Sold out until tomorrow, and a number left

The kitchen is out of sea bass, or of brown rice. Whoever hears it marks it **86** at any screen, and a second
or so later no screen sells it. There are two kinds of out (since 2027-01-02): **Out today**, which is back on
sale by itself tomorrow, and **Stays out**, which is back when somebody brings it back. A choice that is only
a word is marked the same way: with the brown rice out, every dish it comes with is still sold, with another
rice.

And where the kitchen knows how many it has, six ducks, that number can be typed instead of waiting for the
last one to go. The dish stays on sale, its tile says **6 left**, every one sold takes the number down, and at
zero the dish marks itself sold out. The number clears overnight, so yesterday's count is never on today's
menu.

These are the 86 rules of the Menu Engine Design (`menu-engine-design.md`, "86 state"). The number was added
with the owner's yes on 2026-11-15. (Until 2027-01-02 a dish had one switch, and stayed out until somebody
brought it back: a fish that was out on Friday was still out on Monday if nobody thought of it. A choice could
be marked by the hub, and no screen had a way to do it.)

## A dish

**Hold the dish**, then tap **86** at the foot of its sheet. Holding a dish that is already sold out opens its
86 box right away. For each size there are three buttons, and the one that is lit is how it stands:

- **On sale**
- **Out today**: nobody can sell it, and it is on sale again by itself tomorrow. Tomorrow begins at four in the
  morning, so at a bar still pouring at half past twelve it is out until the bar has closed.
- **Stays out**: nobody can sell it until somebody brings it back. For what will not be there tomorrow either.

One tap does it. It is sent at once, and a tap on another of the three changes it. A dish with several sizes
has a row for each, and **All sizes** over them marks them all in one tap.

Under the buttons of each size is **Number left**: type how many can still be sold (1 to 999) and tap **Set**,
or press Enter. The dish stays on sale with that number. Typing a new number starts again from it (the kitchen
made more). **No number** takes the count off and leaves the dish on sale. A dish with several sizes is counted
per size: six pints and four quarts are two numbers.

What the screens show, on every terminal within a second or so:

- **The tile** of a dish that is out says `86` where the price normally is, and the dish cannot be added. With
  a number it says `6 left` there. The price is still on the dish's sheet and on the check. A dish with several
  sizes shows a number on its tile only when every size on sale is counted (the lowest one); otherwise the size
  buttons say it (`Size · 2 left`).
- **Asking for more than there are** is refused with the number: `Only 2 Peking Duck left.` This covers a
  new dish, a larger quantity on a dish already on the check, and the second of two screens ringing in the
  last one at the same moment.

## A choice: the brown rice

**Hold the choice where it is picked**, in the sheet of a dish or in the tray under the dishes. Its 86 box has
the same three buttons, and a row for every place the menu has it. The restaurant's menu has brown rice three
times: in **Rice** (with a dinner), in **Lunch Rice** and in **Sushi options**. **Everywhere** over them marks
all three in one tap, since a kitchen that is out of brown rice is out of it for the sushi too. Where two
choices only share a name (pineapple as a juice, pineapple on a dish), mark the row of the group that is meant.

What is out is crossed out with an `86` wherever it is offered, and the dish is sold with another:

- **Where a dish has to have one of the group**, and came with the one that is out (the white rice of a
  dinner), a tap on its tile asks which other one. With the white rice there, the tap rings it in as it comes.
- **Where it need not have one**, the dish goes without it. Nothing on the check or the ticket says so.
- **"No"** still goes on it: "No onions" asks the kitchen for nothing.

**A choice that is a dish** (the soup with a lunch special, a roll of the maki combination; `modifiers.md`) is
out when the dish is. A hold on it opens the dish's own sheet, as it did, now with **86** at its foot; when it
is out already, the hold opens its 86 box. (There is no 86 on it for a dish that is on no menu open now, nor
for a size that no tile has: the small General Tso's of a combination is not the pint or the quart.)

## Picked before it ran out

- **In a sheet or a tray that is open at the time**, at whatever screen it was marked: what was picked stays
  lit and has the `86` on it, so that it is clear what has to change. The dish cannot be added with it, and an
  extra that ran out is not in the price under it. A tap takes it off, and another is picked. Brought back, it
  is there again at once. Where the last one of a number was sold meanwhile the sheet says so as the number
  ("No General Tso's Chicken (Quart) left").
- **On a check already**, sent to the kitchen or not, the dish stays as it was rung in and keeps its price. Its
  note can be changed, and there can be fewer of it. One more of it, or the same dish made another way with the
  brown rice still on it, would need brown rice: the sheet says "Brown Rice is sold out", and so does the hub.
- **The same round again** (`round-again.md`) crosses out a drink with a choice that is out, as it does a drink
  that is out itself.
- **An order from the website** is made as it was sold: the customer has the dish and its price in writing. It
  goes on the check and to the kitchen whatever is marked here. The website does not know what is out.

## What takes the number down, and what gives it back

- A dish going on a check takes one, times its quantity, whether or not it has been sent to the kitchen.
- A dish that is another dish's choice counts too: a maki combination with a California roll takes one
  California roll, and a lunch special takes one of its soup. (A choice that is only a word, such as brown
  rice, has no number: it is out or it is not.)
- A dish coming off a check gives it back: removed before it was sent, voided after, or its whole order
  voided. The number never goes above the one that was typed.
- **A void gives the dish back even if the kitchen had already made it.** If that one went in the bin, type
  the number again.
- Changing a dish that is on a check (its choices, its note) takes nothing, even when it was the last one and
  the tile already says 86: it gives its own back first. So it can be changed while no hub answers, too.
  Asking for more of it than there are is refused, and the check stays as it was.
- A dish that was on a check before the number was typed is not part of the number: taking it off gives
  nothing back beyond the number typed.

## The list for the manager

Orders screen › **Location** › **Sold out and running low**, the first card. It says how many things are sold
out and how many dishes have a number, and opens the list: what is sold out first, each as the button that
marked it says it (**Out today** or **Stays out**) and with who pressed it, then every counted dish with the
fewest left at the top (`3 of 12 left`). Brown rice that was marked everywhere is one row, which names the
groups it is out in. **Bring back** puts a dish on sale again, and a choice everywhere it was out; **No
number** stops counting a dish and leaves it on sale. Marking one is done where it is rung in, on the order
screen.

With no hub answering the list says **What is sold out could not be read.** with **Try again**. A dish that
could not be brought back says why on its own row ("The hub is not answering", or the hub's own words), and
stays on the list; the row goes back to its line at the next press (`one-look.md`, "A place the hub could
not fill").

The same list is a card on **Today** (`today.md`), where **86 a dish or a choice** finds one by name and opens
its 86 box from there: for an owner who is not at an order screen. In a browser it is a card of the dashboard
(`web-dashboard.md`), with **Bring back** and no way to mark one.

## What the morning clears

At four in the morning, the restaurant's own time (`POS_TIMEZONE`), not at midnight:

- what was **Out today** is on sale again;
- a number left is gone, and a dish that reached zero is on sale again with no number.

What was marked **Stays out** is still out. Every screen is told at that moment, also one that was left on all
night.

**While no hub answers**, a terminal goes by the menu it read last and by the clock: what it knew to be out
until four is on sale on it from then on. What is out is known for every dish the device has seen, also where
the dish itself was saved before it ran out.

## Apps and hubs of different ages

- **A new app with an older hub** has **On sale** and **Stays out**, a size at a time, which is what that hub
  can do. A hold on a choice that is only a word does nothing there, and no screen says that it would.
- **An older app with a new hub** has its one switch, which marks a dish as **Stays out** does. It shows what
  another screen marked for today as sold out, and its switch brings it back. Its list brings a choice back one
  group at a time.

## What it is not

- It is not inventory. Nothing is counted in the walk-in, no ingredient is tracked, and nothing is 86'd by
  itself unless someone typed a number for that dish. The design's auto-86 from stock is still to come and
  still opt-in.
- **The website is not told.** A dish that is out here is still offered there.
- **No day can be picked.** It is tomorrow, or when somebody brings it back.
- **A choice that is only a word has no number left.**
- **An order for another day** is rung in like one for tonight: what is out cannot be on it until it is back.
- A terminal taking orders while no hub answers (the capture-only mode of the offline runbook) sells from
  the number it last saw. When its orders reach the hub, the ones beyond the number are refused with the
  message above, as an order for an 86'd dish already is.
- The number lives on the hub that takes the orders, with the 86 board. The standby hub has it in its
  database and shows it from its next start.

## For developers

- `POST /menu/86` takes `status` `sold_out` or `available` for a `target_id`, a variant or an option. With
  `until: "tonight"` what is sold out ends with the night (`pos.localtime.night_end`); without, it stands until
  `available` is sent. `also` (up to 100 ids) are marked the same in one transaction, and the screens are told
  once: the other sizes, or the same choice in other groups. Nothing is marked where one of them is unknown
  (404 `unknown_id`).
- `remaining` (1 to 999) goes with `available` for one variant; `available` without it takes the count off;
  `sold_out` drops it. 422 `bad_count` for a count on an option, on several, or with `sold_out`.
- `GET /menu/86` lists what is sold out and every counted dish: `status`, `until` (null: when somebody brings
  it back), `by`, and `left` and `total` of a counted one. The same choice marked alike in several groups is
  one row with `groups` (their names) and `also` (the other ids, to send along when it is brought back). The
  board is written down as a type (`backend/src/pos/api/answers/menu.py`: `EightySixBoard`), which both calls
  answer, and every test that reads it holds it to that (`answers.md`).
- Every variant in `GET /menu` and `GET /menu/items/{id}` carries `left` (null when not counted) and `until`.
  The app takes the presence of each key to mean that the hub keeps counts, and that it can mark for tonight.
- `GET /menu` also has `choices`: every option that is only a word, in the groups dishes ask, with its group's
  name, `status` and `until`. The app finds the same choice in other groups by its name (`Menus.places`). That
  rule is the app's alone: the hub marks the ids it is given.
- An 86 does not move the menu's revision, so `GET /menu/revision` says nothing of it: the live feed does
  (`adr/0007-the-hub-tells-the-screens.md`). It says so too when a night ends with something marked for it,
  though nobody wrote anything (`MenuService._ended`, looked for once a second): a screen keeps each dish it
  read until it hears that the menu changed (`apps/pos_app/lib/items_seen.dart`).
- What a device saved of a dish is from the day the menu was last edited, so the app lays the menus it read
  last over it (`markedDish`), and ends what is over by the clock (`asOf`), both in
  `apps/pos_app/lib/eighty_six.dart`.
- The board is `pos.menu.board.Board`, the half of `MenuEngine` that knows what can be sold at a moment.
  `status_of` says sold out at zero, `choice_status` says it of an option and of the dish behind it. In a line
  being priced a default that is out is left out where the group may be empty; where it may not, the line says
  which choice is sold out, and `needs_choice` on the tile makes the app ask.
- The count is two columns on `availability_state` (`remaining`, `total`); a counted row keeps `status`
  available and an `until` of the night's end.
- A priced line carries `uses` (variant id to how many one of the line takes) when it holds other dishes;
  without it a line takes one of its own variant.
- `pos.orders.counts.count_ops` weighs each batch before it is stored, by the difference it makes to what
  its order holds, under `MenuService.counting()` so two requests cannot both take the last one; then
  `MenuService.take` moves the numbers and tells the screens the menu changed. With no dish counted nothing
  is locked and no order is read. That lock is asked for ahead of the ones of the guests' points and of the
  discounts (`spending`, `adjusting`) and never with either in hand: `take` comes after they are let go of,
  and only for a batch that took something. (It came before, and for every batch: the first number of the
  night typed between two discounts left the two waiting for each other, and every screen behind them, until
  the hub was started again.)
- The menu's problem code for a counted dish at zero is `none_left` (a hand 86 stays `sold_out`). The price
  preview (`POST /menu/price`) leaves it out, since the dish being previewed may be the last one, already
  on the check. The app knows which it is: its sheet says it of a new dish, also once the hub has answered,
  and not of a line that is opened again (`localPrice` in `apps/pos_app/lib/local_order.dart`: `allSold`, what
  the menus read last have at zero, and `rung`).
- A line that takes the place of another with the same choices, and no more of it, keeps its price whatever
  the menu says against it (`same_choices`, `voids.md`). The app's sheet goes by the same rule (`sameDish`).
