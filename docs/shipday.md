# Shipday

The restaurant dispatches its deliveries in **Shipday**: GloriaFood hands an accepted delivery order to
Shipday, somebody gives it to a driver there, and the driver says in Shipday's app how far along it is. The
same order also arrives on the POS by GloriaFood's own road (`online-orders.md`), and until now the two knew
nothing of each other.

Mike asked for this on 2026-11-27: "I currently use shipday to handle delivery orders for gloriafood. I would
like to sync and potentially use shipday for delivery orders with this POS. Basically I want to be able to
perform both read and write with shipday API to perform tasks that is normally handled by the shipday app
(things like assign drivers, get delivery travel times, update order status, etc). This way I can do do
everything from the pos-app without using the shipday apps."

It is built in pieces. **The first piece reads.** The hub asks Shipday, with the restaurant's own key, for its
deliveries and its drivers, and the app shows them, each delivery beside the check it is on the POS. **The
second gives a delivery to a driver, and takes it back** ("Giving a delivery to a driver"). **The third marks
a delivery as it goes**: started, picked up, delivered, or failed ("Marking a delivery as it goes"). **The
fourth lets Shipday move the check**: a delivery picked up in Shipday takes its check Out on the POS, and one
delivered there closes it, by itself ("Shipday moves the check"). **The fifth says that a delivery is ready
for pickup**: the food is made and waits for its driver. The hub says it by itself when the delivery's check
is marked Ready on the POS, and a button says it for the odd one, which marks the check Ready in turn
("Saying it is ready for pickup"). **The
sixth sends a delivery taken at the POS to Shipday**: a phone order, or one rung up at the counter, which
Shipday did not know of, becomes a delivery there by a tap on **Send to Shipday** ("Sending a POS delivery to
Shipday"). **The seventh puts it all on the Deliveries screen**: Shipday's deliveries and the POS's own stand
together, every delivery once, and the screen Shipday had to itself is gone ("What you see").

Those are all the POS ever changes in Shipday: a driver given, taken back, a mark, ready for pickup, and a
delivery made of a POS check. All but one happen only by a tap that says so, never by themselves; ready for
pickup is the one thing the hub tells Shipday on its own. Making a delivery is the one call that carries
something of the POS to Shipday: the customer's name, address and phone number, the dishes and the money.

Nothing here was ever tried against Shipday itself: see "Never tried for real" before relying on it.

## What you see

**Deliveries** on the Orders screen: the screen the POS's own deliveries are on (`delivery.md`, "The
Deliveries screen"). Shipday had a screen of its own under More at first. The owner asked for one on
2026-11-28: "shipday and deliveries should be combined instead of two different screens. Also for shipday,
allow option mark order as delivered (sometimes staff delivers the order without using the app). Shipday
orders on the POS should get updated from shipday (sometimes people will use the shipday app instead of the
pos app)."

The button is there once the hub has a key for Shipday, also where nobody of the restaurant's own staff
delivers, and says how things stand in Shipday without opening it: "2 need a driver", or "3 out". Anyone
signed in sees it.

**Every delivery is on the screen once.** A delivery is a check on the POS, a delivery in Shipday, or both.
An order from the website is both: GloriaFood hands it to Shipday, and it arrives on the POS by its own
road. A phone order is a check alone until somebody sends it to Shipday. A delivery typed into Shipday's
own app is Shipday's alone. Where it is both, it is **one card**, which says what the POS says of it and
what Shipday says, and has the buttons of both.

The screen, from the top:

- **Shipday drivers on shift**: each driver who said in Shipday's app that they are working, with how many
  deliveries they have that are not finished, or "free". The one with the least comes first: that is who
  can take the next one. Under them, in small type, who is off shift.
- **Waiting**: what nobody has taken yet. The POS's checks that have not left, the packed ones first, and
  after them what Shipday has that needs a driver and is on no open check here.
- **With a Shipday driver**: given to one of Shipday's drivers who has not picked it up. Shipday's own three
  steps show on each: *Not accepted yet* (offered, and the driver has not said yes), *Accepted*, *Started*.
- **Out**: under each driver's name, what they have out and since when, the driver who has been out the
  longest first. The restaurant's own staff stand by their names, Shipday's drivers with "(Shipday)" behind
  theirs. A delivery Shipday says was picked up stands here under its driver from that moment, also before
  its check has moved.
- **Finished in Shipday today**, folded shut until tapped: what left Shipday's list during this day of
  service, the last first, each with what became of it: *Delivered*, *Failed*, *Incomplete*, or *No longer
  listed* when Shipday did not say (a delivery that was deleted there, say).

**The card of a check** is the one the Deliveries screen always had (number and name, **READY** or
"cooking", the address, the note for the driver, when it was promised, what is to pay, and the arrow that
opens the order), and under that, what there is to say of Shipday:

- **"Shipday:"** who has it there and the last thing that happened ("Shipday: Tom Reyes · picked up 6:20 PM"),
  and, where Shipday says, **when it is expected at the customer's** ("there about 6:38 PM").
- **Give to a driver** on one nobody has, and **Take it back** on one a driver has and has not picked up
  ("Giving a delivery to a driver").
- **Mark…** on one that is not finished: says in Shipday how far along it is ("Marking a delivery as it
  goes").
- **Ready for pickup** on one that was not picked up yet: tells Shipday the food is made. Afterwards the card
  says "Ready for pickup · told 6:30 PM" instead, and it says the same when the hub told Shipday by itself
  because the check was marked Ready ("Saying it is ready for pickup").
- The number Shipday's own apps show it by, to find it there, and how the hub knew the check where it was
  not by that number ("sent from the POS", "matched by phone number").
- Or **Not in Shipday**, with **Send to Shipday** where the hub can send it, or what it lacks ("Sending a POS
  delivery to Shipday").
- One that is out has **Delivered** and **Came back**, as ever. What is done in Shipday alone is the quiet
  button beside them, and a bag that has left is no longer handed to a Shipday driver or said to be ready.

**The card of a delivery that is on no open check here** is Shipday's own: the customer's name and where it
stands in Shipday's words, the address, who has it and the last thing that happened, the customer's number,
what they pay and whether in cash or by card, the time they wanted it for, the note for the driver, and the
same buttons. It names **the check it was on the POS** where the hub knows one ("Check #12 · closed"): a tap
opens it, and Back returns here. One the hub finds no check for says **Not on the POS**.

**A delivery leaves in one of two ways**, and both are on the screen:

- **One of the restaurant's own staff takes it**: tap the bags that leave together, then **Out with…** and
  the name, as before Shipday (`delivery.md`, "Sending one out"). That works for a check that is in Shipday
  too. Shipday is told nothing by it; **Delivered** tells it afterwards.
- **One of Shipday's drivers takes it**: **Give to a driver** on its card. A check that is not in Shipday
  is sent there first, with **Send to Shipday**.

**Delivered does both.** On a check that is a delivery in Shipday, **Delivered** asks once ("#14 Linda is
closed as delivered, and its delivery leaves Shipday's active deliveries as Delivered. That cannot be taken
back from the POS."), closes the check and ends the delivery in Shipday ("Marking a delivery as it goes").
That is the one tap for a delivery somebody brought without Shipday's app.

**What somebody does in Shipday's own app shows here.** The hub asks Shipday every twenty seconds while the
screen is open ("How often Shipday is asked"), and a card moves to where Shipday says it stands: under With a
Shipday driver when a driver is given it there, under that driver's name when it is picked up, off the
screen when it is delivered and its check closed ("Shipday moves the check").

The circle arrow at the top asks Shipday now instead of waiting for the hub's next turn. **Runs** beside it
is the POS's own drivers' day (`delivery.md`, "Runs"): what Shipday's drivers carried is not in it.

On a tablet or a Mac what waits stands on the left and who has what on the right; on a phone one under the
other.

When Shipday does not answer, a red line across the top says why (it refused the key, it cannot be reached,
it is asked too often), and the cards keep what Shipday last said. The POS's own deliveries go on as ever:
with no key for Shipday at all, the screen is the one it was and says nothing of Shipday.

## Giving a delivery to a driver

**Give to a driver**, on a delivery that waits and is in Shipday, opens **Who takes it?**: the drivers who are
on shift in Shipday, as buttons, each with how many deliveries they have that are not finished ("free", "2
out"), the one with the least first. It is the picker **Out with…** has, with Shipday's drivers. **A tap on a
name gives the delivery to that driver**, and Shipday tells the driver as it does when it is done in Shipday's
own app. Cancel, or a tap beside the list, gives it to nobody. Who is off shift is named under the buttons and
cannot be picked: a driver goes on shift in Shipday's own app.

**Take it back**, on a delivery under With a Shipday driver, asks first ("Take it back from Tom Reyes?").
Then nobody has it, it is under Waiting again, and it can be given to somebody else. That is also how a
delivery goes from one driver to another: taken back, then given. One that was picked up has no such
button: what is on its way is not taken from the driver who carries it.

Anybody who is signed in can do both, as anybody hands a bag to one of the restaurant's own drivers.
The hub writes into its log who asked, with Shipday's own numbers for the delivery and the driver and
nothing of the customer.

What the hub does with a tap:

1. **It asks Shipday for its list first**, and sends nothing if the delivery no longer stands as the screen
   showed it: it left the list, somebody gave it to a driver in Shipday's own app a moment ago, another
   driver has it, it was picked up. The screen then says which ("Wei Zhang has it already. Nothing was
   changed.") and shows the list as it now is.
2. **It asks Shipday for the one change.** Only Shipday's own numbers for the delivery and the driver go
   with it. Nothing of the POS does.
3. **It asks for the list again**, so every screen shows what Shipday now says. The screen that asked says
   "Given to Tom Reyes."

When Shipday will not do it, the screen says so, with Shipday's own words where it gave any ("Shipday would
not do it: ..."). When Shipday's answer never comes, the list read after it settles whether it was done.
When the hub itself does not answer, the screen says that it may have been done and to look at the list.
While the hub is asking, the card says "Asking Shipday…" and takes no second tap.

Giving a delivery to a driver and taking it back are never done by the hub on its own: not on a timer, not
when a check changes, not when a driver signs in on the POS.

## Marking a delivery as it goes

A driver says in Shipday's app how far along a delivery is. **Mark…**, on a delivery that is not finished,
says it from the POS instead: for a driver whose phone is dead, one who forgot, or a delivery that will not
be made. It opens **Mark it as…**, which names the delivery, who has it and where it stands now, and shows
as buttons only what it can be marked as from there, in Shipday's own words:

| Where it stands | What it can be marked as |
| --- | --- |
| A driver has it: *Not accepted yet*, *Accepted* | Started, Picked up, Delivered, Failed, Incomplete |
| *Started* | Picked up, Delivered, Failed, Incomplete |
| *Picked up* | Ready to deliver, Delivered, Failed, Incomplete |
| *Ready to deliver* | Delivered, Failed, Incomplete |
| Nobody has it | Delivered, Failed, Incomplete |

It goes forward only. A delivery is not marked back to an earlier step from the POS, and one nobody has is
not marked started or picked up: it is given to a driver first. Those rules are the hub's, and they are a
careful reading: Shipday's page names the six words and says nothing about which may follow which ("Never
tried for real").

**A delivery nobody has can be marked Delivered** (Mike, 2026-11-28: "sometimes staff delivers the order
without using the app"). Somebody of the restaurant's own took the bag, nobody was given it in Shipday, and
it would otherwise wait for a driver in Shipday all night. **Mark…**, **Delivered** ends it in Shipday, and
its check follows like any other: closed as delivered unless money is still due. No driver of Shipday's is
written on the check, since none took it. Whether Shipday takes Delivered for a delivery without a driver is
not on its pages: if it does not, the screen says "Shipday would not do it".

**Delivered on the check's own card does the same from the other end.** A check that is out, with one of
the restaurant's own staff or with a Shipday driver, has **Delivered** on the Deliveries screen. Where the
check is a delivery in Shipday that can be marked delivered from where it stands, the button asks once and
says both things it does, then:

1. **The check is closed first**, as Delivered always closed it. Money still due is asked for, and whoever
   backs out of that question has changed nothing: Shipday is told nothing either.
2. **Then Shipday is told Delivered**, by the same careful road as Mark… (the list first, the one change, the
   list again). The screen says "Delivered. Shipday has it as delivered too."

Where Shipday will not take it, or its answer never comes, the check stays closed and the screen says so:
"The check is closed as delivered. The delivery in Shipday is not: …", or "may not be" where it was the hub's
own answer that was lost, or the hub that failed on it. The delivery is then still on the
screen as Shipday's own, with **Mark…** to end it there. On a check that is not in Shipday, on a hub that
does not mark deliveries, and with nobody signed in, **Delivered** closes the check and asks nothing, as it
did. **Came back** is the POS's alone: it tells Shipday nothing.

**Started, Picked up and Ready to deliver are sent on the tap**, as in the driver's app. **Delivered,
Failed and Incomplete end the delivery and ask first** ("Mark it delivered? Mei Lin's delivery leaves
Shipday's active deliveries as Delivered. That cannot be taken back from the POS."). Failed and Incomplete
stand apart under "It will not be delivered:". What an ended delivery was marked as shows on it under
Finished in Shipday today.

**A mark made by mistake is put right in Shipday's own app.** The POS has no way back, on purpose: it would
have to guess what Shipday allows.

The hub is as careful as with a driver:

1. **It asks Shipday for its list first**, and sends nothing if the delivery no longer stands where the
   screen showed it: the driver marked it in the meantime, it was given to somebody or taken back, it left
   the list. The screen says so ("Shipday has it as "Picked up" by now. Nothing was changed.") and shows the
   list as it now is. A second look and a second tap mark it from where it really stands.
2. **It asks Shipday for the one change**: Shipday's number for the delivery and the one word.
3. **It asks for the list again.** The screen that asked says "Marked picked up."

What Shipday refuses, an answer that never comes and a hub that does not answer are told as with a driver.
Anybody who is signed in can mark a delivery, and the hub's log has who did, with Shipday's number and the
word and nothing of the customer.

**A mark made here moves the check like the driver's own.** The hub follows what Shipday says, whoever said
it: a delivery marked Picked up from the POS takes its check Out, and one marked Delivered closes it unless
money is still due ("Shipday moves the check"). Where that is so, the asking before Delivered says it:
"Check #9 follows: it is closed as delivered, unless money is still due on it." Whether Shipday sends the
customer its own text when a delivery is marked from here, as it may when the driver marks it, is not
written on Shipday's pages.

## Saying it is ready for pickup

Shipday has a mark of its own for an order whose food is made and waits for its driver: "ready to pickup".
The POS sets it in two ways.

### By itself, when the check is marked Ready

The owner chose this on 2026-11-28, from three ways it could go: "By itself when the check is Ready. When a
delivery's check is marked Ready on the POS, the hub tells Shipday it is ready for pickup. A button on the
Shipday screen stays for the odd one." (The button is on the delivery's card on the Deliveries screen now.)

So whoever bags a delivery marks its check **Ready** on the POS as ever, and that is all: the hub tells
Shipday. The delivery's card then says **"Ready for pickup · told 6:30 PM"**, and the check's
history says "Told Shipday it is ready for pickup · By itself, as the check was marked Ready".

Which delivery the hub tells Shipday of:

- one Shipday lists that **was not picked up** there, with a driver or without one (the food can be made
  before a driver is found);
- that the hub **found a check for** ("Which check a delivery is");
- whose check is an **open delivery standing at Ready**. Who marked it makes no difference: a person at a
  screen, the kitchen's last mark where the location has the kitchen mark to-go orders Ready
  (`kitchen-screens.md`, "Ready by itself"), or the website's own word that the order is ready
  (`online-orders.md`);
- whose check is **of the day that is running**. A check left open from another day and standing at Ready
  tells Shipday nothing by itself the morning after: the button on its card is the way;
- and that **was not told yet**.

**How soon.** A screen that marks a delivery Ready (a kitchen screen's last mark too) has the hub ask Shipday
at once, so Shipday is told within a few seconds. A check that became Ready another way (the website's word) is told at the hub's next asking
("How often Shipday is asked").

**Once.** That Shipday was told is written on the check, after Shipday answered yes. A hub that restarts
reads it there, and so does the location's other hub, so neither tells Shipday a second time. A check taken
back from Ready and marked Ready again is not told again either: Shipday has no call that takes the word
back, and it was told.

**When Shipday does not answer**, the hub tries again a minute later, three times in all. **When Shipday
refuses**, it does not ask the same again: only when the delivery stands elsewhere in Shipday (another driver
has it, the driver accepted or started) does it try afresh. Either way the delivery keeps its **Ready for
pickup** button on its card, and nothing on the POS is held up: the check is Ready whatever Shipday
says. The hub's log says what happened, with the check's number and Shipday's number and nothing of the
customer.

**Nothing else moves.** No text is sent (a delivery that is ready is brought; nobody is asked to come for
it). The check is not changed beyond the line that says Shipday was told. A hub that stands by (the
location's second hub while the first serves) tells Shipday nothing.

**Turning it off.** **Location**, a manager's PIN, and under **Shipday moves the check**: **Ready tells
Shipday**. It is on to start, and saved with the Save bar like the rest of that screen. Off, Shipday is told
only by the button. Turned on again, the hub tells Shipday at its next asking of every delivery whose check
stands at Ready and was not told, also the ones marked meanwhile. Without a key for Shipday the switch does
nothing either way.

### The button, for the odd one

**Ready for pickup**, on a delivery that was not picked up yet, tells Shipday the same by hand: for a
delivery the hub found no check for, one whose check nobody marks, or one the hub could not tell. One tap
sends it, with no question first, like Started or Picked up: it ends nothing and takes nothing from anybody.
The screen says "Shipday was told it is ready for pickup."

It is offered on a delivery **with a driver or without one**. Where the delivery has its driver, it is the
button that stands out on the card and **Mark…** is the quiet one beside it; on one that still needs a
driver, **Give to a driver** stands out. It is not offered once the delivery was picked up, or finished, or
once Shipday was told (by the button or by the hub itself).

**Afterwards the card says "Ready for pickup · told 6:30 PM"**, and the button is gone from it. The delivery
stands where it stood ("Accepted", "Started"): ready for pickup is no step of Shipday's, and its list is not
moved by it. Where the delivery has a check, the check's history says who told Shipday ("Told Shipday it is
ready for pickup", by Amy), and the hub does not tell Shipday again when that check is marked Ready later.

**The button marks the check Ready too.** The owner asked for it on 2026-11-30: "make a shipday order
ready doesn't make the order ready in the pos. They should be sync." So a tap on **Ready for pickup** on a
delivery whose check is still cooking marks that check **Ready** on the POS, once Shipday answered yes: the
card says "ready", the list of orders shows it under Ready, the kitchen's screen lets go of it, and the
check's history says who marked it, with the line that Shipday was told. The screen says "Shipday was told
it is ready for pickup, and check #14 is marked Ready." So Ready goes both ways: mark the check and Shipday
is told, or tap the button and the check is marked.

- **Only a check somebody could have marked Ready at the POS.** It is an open delivery that stands at
  cooking, and the kitchen has it. A check nobody sent to the kitchen, and one sent ahead for a later time
  whose ticket has not printed yet, stay as they are: the POS's own **Ready** button is not offered for
  those either. So do a check that is out, closed or voided.
- **No text is sent**, as for any delivery marked Ready: it is brought to the customer.
- **What a person does afterwards stands.** A check taken back to cooking is not marked Ready again.
- **Whatever the two switches under Location say.** They are about what the hub does by itself; this is a
  person saying at the POS that the food is made.
- **Not when Shipday refused or did not answer.** Then nothing was told as far as the hub knows, and the
  check stays as it is.

**Ready made in Shipday's own app does not reach the POS.** Shipday's list, its order and its webhooks have
no word that says a delivery was marked ready (read again on 2026-11-30), so the hub cannot see it. Tap
**Ready for pickup** on the card here, or mark the check Ready, and both sides say the same.

The hub is as careful as with a mark: it asks Shipday for its list first and sends nothing for a delivery
that was picked up in the meantime ("It was picked up already. Nothing was changed.") or left the list; then
it sends the one thing, Shipday's number for the delivery and `readyToPickup: true`; then it asks for the
list again. Anybody who is signed in can do it, as anybody bags an order, and the hub's log has who did, with
Shipday's number and nothing of the customer.

### What "told" means

**That line is the hub's word, not Shipday's.** Nothing Shipday answers about a delivery says whether it was
marked ready, so the hub cannot read it back: it writes down that Shipday answered yes, and when. Three
things follow:

- **A delivery marked ready in Shipday's own app shows nothing here**, still has the button, its check is
  not marked Ready, and it is told once more by the hub when its check is marked Ready. Telling Shipday
  twice does no harm as far as its pages say.
- **Of a delivery that has no check here, only the hub's memory knows.** A hub that restarts offers the
  button for it again. The same after midnight of the day of service, and with another key. One that has a
  check keeps the word on the check.
- **An answer that never came cannot be settled by looking.** After a tap the screen says "It may not have
  been told. Tap again to be sure.", and the button stays. The hub's own telling is simply tried again.

**It cannot be taken back from the POS**, like a mark.

What Shipday does with it (whether the driver's app rings, whether a driver not yet found is told later) is
not written on Shipday's pages ("Never tried for real").

## Shipday moves the check

The owner chose this on 2026-11-28, from three ways the two could go together: "Shipday moves the check.
When a driver marks picked up or delivered in Shipday, the check goes Out or Delivered by itself. The POS
sends no second text, and a check with money due stays open."

So nobody taps Out and Delivered on the POS for a delivery that Shipday's driver carries. Each time the hub
has asked Shipday ("How often Shipday is asked"), it looks at every delivery it found a check for ("Which
check a delivery is") and makes the check say the same:

| Shipday says | The check on the POS |
| --- | --- |
| *Picked up*, *Ready to deliver* | goes **Out**, with Shipday's driver and the time Shipday says it was picked up |
| *Delivered*, nothing left to pay | is marked **delivered** and **closed** |
| *Delivered*, money still due | **stays open**, out with its driver, and says "Shipday: delivered 6:55 PM" |
| *Failed*, *Incomplete* | stays where it is, and says "Shipday: failed 7:02 PM" |
| anything before picked up | nothing |

**Out.** The check stands under Out on the Deliveries screen and in the list of checks like one somebody
sent out, under the driver's name as Shipday has it with "(Shipday)" behind it ("Tom Reyes (Shipday)"), so
nobody takes them for a Tom on the POS's own staff. Shipday's drivers are not added to the POS's staff: they
have no PIN and cannot be picked on the POS. The day's **Runs** count them like any driver (`delivery.md`).

**No second text.** A check somebody sends out on the POS texts its customer that the order is on its way.
One that Shipday takes out texts nobody: Shipday tells the customer itself. That is the only difference.

**Delivered.** A check with nothing left to pay (paid online, or paid at the counter before it left) is
marked delivered and closed, as when somebody taps Delivered. One the hub never saw leave goes Out first in
the same moment, so its history and the day's runs say who took it.

**Money still due.** The check is not closed behind the money. It stays open and out with its driver, and
every place that shows it says what Shipday said: the card on the Deliveries screen ("$21.40 due" and under
it "Shipday: delivered 6:55 PM"), its line in the list of checks, and the strip at the top of the order.
Whoever takes the money taps **Delivered** as ever, which asks for the payment first. If the payment is
taken on the order itself and the check left open, the hub closes it the next time it asks Shipday.

**Failed, Incomplete.** A person decides what becomes of the bag and of the check: **Came back** on the
Deliveries screen puts it with the waiting ones again, or the check is voided. The check says "Shipday:
failed 7:02 PM" until then.

What keeps it from doing harm:

- **Only forward, and only an open delivery.** A check that is closed or voided, one that is no delivery any
  more (the customer comes for it after all), and one somebody marked delivered already stay as they are. A
  check that is out already, with whoever, is not sent out again.
- **Only what a person could have tapped.** A check the kitchen never had (nothing sent, not marked ready)
  is not moved, as the POS's own Out refuses it. It says "Shipday: picked up 6:40 PM" so somebody sees that
  the bag is gone and the check never went to the kitchen.
- **Once.** The hub writes each step of a delivery one time, however often it asks. What a person does
  afterwards stands: a bag that came back is not sent out again because Shipday still says picked up
  (another driver picking it up is a new step), and a check a manager opened again is not closed again.
- **One way.** The hub tells Shipday nothing of a check by itself because of this: Out tapped on the POS,
  Came back, and a check closed anywhere else say nothing there. What the POS says in Shipday is said by a
  tap that names it: Mark…, and **Delivered** on the Deliveries screen, which asks first ("Marking a
  delivery as it goes"). (Ready is the one thing the hub tells Shipday on its own: "Saying it is ready for
  pickup".)
- **Only a check the hub is sure of.** A delivery it found no check for moves nothing.

**How soon.** At the hub's next asking: within twenty seconds while the Deliveries screen is open somewhere,
within about a minute while any terminal is on, and up to five minutes when none is.

**The time on it.** The check keeps the moment Shipday names, where that is within the last 45 minutes;
otherwise the moment the hub heard. Shipday's times come without a zone ("Never tried for real"), and a
time read in the wrong zone would be off by hours, which this catches.

**A check's history** (`check-history.md`) says what the hub did for Shipday as Shipday's: "Left with Tom
Reyes", "Marked delivered", "Closed the check", each by **Shipday**. Where the check stayed as it was, a
step of its own says what Shipday said: "Shipday says it was delivered", "Shipday says the delivery failed".

**Turning it off.** **Location**, a manager's PIN, and in the card with the delivery fee: **Shipday moves the
check**. It is on to start, and saved with the Save bar like the rest of that screen. Off, a check stays
where it is whatever Shipday says, Out and Delivered are tapped on the POS as before, and the Deliveries
screen goes on showing and changing Shipday. Without a key for Shipday the switch does nothing either way.

What it cannot do:

- **A hub that restarts** knows nothing of what finished in Shipday before the restart. A delivery that was
  delivered while the hub was down stays Out on the POS until somebody taps Delivered.
- **A check of another day that was closed.** Today's checks are looked at, and every delivery check that
  is still open from another day ("Which check a delivery is"). So a delivery nobody ended overnight still
  moves its check the morning after; one whose check was closed or voided before the night ended moves
  nothing.
- **The POS's own deliveries** (phone and counter orders) are in Shipday only once somebody sent them there
  ("Sending a POS delivery to Shipday"). Until then nothing moves them.

**One delivery does not hold up the others.** The hub takes each delivery by itself, here and where it
writes on a check that it is in Shipday or tells Shipday that one is ready. A delivery whose check cannot be
written on, for what is in that delivery, is passed by and tried again at the next asking. The hub's lines
say so once in an hour, by Shipday's id and the check's number:
`shipday: moving its check as Shipday says went wrong for its order 7001, check #12 (ValueError)`. The
deliveries after it move as always. A database that is away ends the turn for all of them, as before, and
the next asking tries again.

**What a stranger typed.** A customer's name, a note and a driver's name are read as one line with nothing
in it that cannot be printed, half of an emoji included, and a number, an amount or a time that is none
reads as nothing (`operations.md`, "Text no store can keep is taken out first").

## Sending a POS delivery to Shipday

Mike chose this on 2026-11-28: "By a tap on the delivery" (the other ways offered were by itself when the
check goes to the kitchen, and not at all). **Nothing goes to Shipday by itself.**

A delivery that came from the website is in Shipday already: GloriaFood hands it over. A delivery somebody
took at the POS (on the phone, at the counter) is on the POS alone, and a Shipday driver could only be given
it after it was typed into Shipday's own app. Now its card on the Deliveries screen says **Not in Shipday**
and has **Send to Shipday**. (At first these stood in a list of their own, "On the POS, not in Shipday", on
Shipday's screen; with the one screen the button is on the check's card under Waiting.)

**Send to Shipday asks first.** The question says that this makes a real delivery in Shipday, what Shipday
is sent, where the driver picks it up, and that Shipday may text the customer. Cancel sends nothing. On
**Send to Shipday** the hub:

1. reads Shipday's list, and sends nothing where Shipday already has this check (below);
2. sends the delivery;
3. reads the list again, and the screen says what came of it: "Sent to Shipday as no. 14-K7QD. It needs a
   driver now."

From then on it is a delivery in Shipday like any other. Its card says how it stands there ("Shipday: No
driver", "Shipday no. 14-K7QD · sent from the POS") and has **Give to a driver**, and everything above
applies to it: it is given to a driver, marked, a
check marked Ready tells Shipday it is ready for pickup, and what Shipday says moves the check (picked up
takes it Out, delivered closes it unless money is due). The check's history says "Sent to Shipday", by whom,
and under which number.

**What Shipday is sent**, and nothing else:

- the customer's name (or "Customer" where the check has none), the address and the phone number;
- the note for the driver, as typed on the check;
- the dishes by name, with how many and the price of each (no choices, no kitchen notes, no allergies);
- the tax, the delivery fee, what came off, and the total;
- how it is paid: **cash** where money is still due on the check, which the driver takes at the door, and
  **credit card** where nothing is due. Where part is paid, the driver's note starts with "Collect $12.00 at
  the door (the rest is paid)."
- the time it is wanted for, where the check has one;
- that it came from the POS;
- the restaurant's name and address, which is where the driver picks it up (below).

**Which delivery has the button.** One of the day that is running (a check left open from another day is
not offered), that is open, has a dish on it, did not come from the website, was
not sent before, has not left with one of the POS's own drivers, and that Shipday has no delivery for
already (somebody typed it into Shipday: the hub finds it by the customer's phone number, and the card says
what Shipday says of it). One without a phone number Shipday can take (ten digits, with the area code) has
no button and says so in red: add the number on the check. A delivery the POS's own driver takes is simply
never sent: once it is Out, its card has no button. An order from the website that Shipday does not list
yet says "Not in Shipday" for that moment and has no button either: GloriaFood hands it over, and sending
it from here would make it twice.

**A check is in Shipday once.** It goes there under a number of its own: the check's number as the bag says
it, and four letters and digits that are only this check's ("14-K7QD"). Before anything is sent, the hub
reads Shipday's list, and a delivery already there under that number is this check's: nothing is sent, and
the screen says "It is in Shipday already". That it was sent is written on the check, so it is not offered
again after the delivery has left Shipday's list, on this hub or the location's other one. If Shipday's
answer never comes, the screen says that it may have been made all the same; if it was, it shows up by
itself at the next reading, and the hub will not send that check again for three minutes.

**The restaurant's name and address.** Shipday wants both with every delivery. **Location**, a manager's
PIN, and in the card with the delivery fee: **Shipday pickup**. Left empty, the hub's own name for the
restaurant and the address the delivery fee starts from stand in, and the row says what Shipday would be
told. Where the hub knows neither, the row says so in red, no card has the button, and a line under the
Waiting heading says what is missing.

**What it does not do:**

- **A check that changes after it was sent** (a dish more, another address, money taken) changes nothing in
  Shipday: the delivery there stays as it was sent. Change it in Shipday's own app, or tell the driver.
- **It cannot be taken back from the POS.** A delivery sent by mistake is ended in Shipday: **Mark…**,
  **Incomplete**, here or in Shipday's app. Its check then stays as it is, and is not offered again.
- **A voided check's delivery stays in Shipday** until somebody ends it there, the same way.
- **Nothing is sent by itself**, and nobody but a person signed in at a terminal sends anything.

## Setting it up

1. In Shipday's Dispatch Dashboard (dispatch.shipday.com), under **My Account**, copy the **API key**.
2. On a terminal: the Orders screen, **More**, **Location**, a manager's PIN, **Keys and connections**, and
   the card **Shipday (deliveries)**. **Type the key**, paste it, Save.
3. **Try it**. The hub asks Shipday once and says what it listed: "Shipday answered: the key works. It lists
   2 deliveries out, 4 drivers, 1 on shift." Or why not.

The key is sealed on the hub like every other (`hub-keys.md`) and never shown again. **Remove** on the same
card stops the asking, and the Deliveries screen says nothing of Shipday any more. Never send the key to
anybody in a message: it lets its holder change the restaurant's deliveries.

To send the POS's own deliveries to Shipday, look at **Shipday pickup** under Location once: it says the
restaurant's name and address as Shipday will be told them, and a tap changes them.

With the key on the hub, whoever is signed in at a terminal can give a delivery to a driver, take it back,
mark it as it goes, say that it is ready for pickup, and send a delivery taken at the POS to Shipday. There
is no switch that leaves the reading on and turns those off. From then on the hub also does two things by itself, each with a switch of its own under
Location: it moves the checks as Shipday says ("Shipday moves the check"), and it tells Shipday that a
delivery is ready for pickup when its check is marked Ready ("Saying it is ready for pickup").

## Which check a delivery is

GloriaFood gives the same order to the POS and to Shipday, and neither tells the other. The hub puts the two
together by what both carry, each time a screen asks:

0. **A check that was sent to Shipday from the POS** is the delivery Shipday has under that check's own
   number ("14-K7QD"), or by Shipday's own id where the check has it written on. This goes before the rest,
   and the card says "sent from the POS".
1. **GloriaFood's number for the order.** The POS keeps it with an online order. Where the number Shipday
   shows the delivery by is that number, or has it in it ("#1270166229"), it is the same order.
2. **The customer's phone number**, among the deliveries on the POS the first rule left over. The card
   then says "matched by phone number". A customer with two deliveries is told apart first by the day (a
   delivery is the check of the day of service it was placed on), then by the house number of the address;
   where that does not settle it, **nothing is matched**. A wrong check beside a delivery is worse than
   none.

Whether Shipday's GloriaFood link numbers its deliveries with GloriaFood's own number could not be read
anywhere. If it does not, the phone number carries the matching. Either way a check is on one delivery at
most.

**Which checks are looked at.** Today's deliveries on the POS (the day of service that is running, which
ends at 4 in the morning), voided ones too: a delivery still out in Shipday whose check was voided is worth
seeing. And **every delivery check that is still open from another day**. The Deliveries screen lists every
open delivery of the last three days, so one that nobody ended in Shipday and nobody closed on the POS is
still there the morning after, and it is still the same delivery. (One older than that is off the POS's
lists, `left-open.md`: where Shipday still has it going, it stands as Shipday's own card, which names its
check. Until 2026-11-30 only today's were looked at, and from 4 in the morning each such delivery was on the
screen twice: as its check, "Not in Shipday", and as Shipday's own card, "Not on the POS". The owner saw it
at 5:59 that morning: "under deliveries, I'm getting two deliveries for each delivery order.")

A check of another day is treated with more care than today's:

- **By the phone number it is a delivery only where it was opened on the day the delivery was placed.** A
  regular who orders again today is in Shipday a moment before the new check is on the POS, and that
  delivery is not last night's check. Where Shipday does not say when a delivery was placed, such a check is
  not matched by phone at all. GloriaFood's number, and a check sent from the POS, say it whatever the day.
- **The hub tells Shipday nothing about it by itself**: standing at Ready, it is not said ready for pickup
  the morning after ("Saying it is ready for pickup"). The buttons on its card work as ever.
- **It is not offered to be sent to Shipday** ("Sending a POS delivery to Shipday").

What Shipday says of it still moves it ("Shipday moves the check"), which is how such a check ends when the
driver marks it delivered late.

## How often Shipday is asked

The hub sits behind the restaurant's router, where Shipday cannot reach it, so the hub asks:

| When | How often |
| --- | --- |
| The Deliveries screen is open somewhere | every 20 seconds |
| A terminal is on, the screen is not open | once a minute, for the words on the button |
| No terminal has asked the hub for ten minutes (the restaurant is shut) | every 5 minutes |

A screen that opens after a quiet spell has Shipday asked at once. The drivers are asked for each time the
deliveries are, so a driver who goes on shift in Shipday's own app is on the Deliveries screen, and in "Who
takes it?", within about 20 seconds while the screen is open. (They were asked for once a minute at first,
and a driver was up to a minute in coming.) The circle arrow at the top of the screen asks at once.
A delivery that leaves the list is asked after by its number, so the screen can say what became of it.

**When it is there** comes from a call Shipday's pages say is "only available for customer having premium
plans". The hub tries it for the deliveries a driver has started, each once a minute. If Shipday refuses,
the hub stops trying for an hour, the card under Keys and connections says the plan leaves it out, and the
screen shows whatever arrival time Shipday put on the order itself, which may be none.

Shipday is never hurried: told that it is asked too often, the hub waits a minute, then two, up to ten.
Told so about one order that left its list, the hub goes on reading the list, rests only that question
for a minute and does not ask "when it is there" in that round; such an answer is not counted as a try,
so an order is not taken for gone because Shipday was busy.

A round a person asked for (the circle arrow, a tap that changes a delivery, trying the key) reads the
list and the drivers, and what became of the one delivery the tap is about. What became of the other
orders that left and how far away each driver is are asked by the hub's own round, which comes at once
where an order left. When Shipday gives the list and then no answer for the drivers, the list is shown
as it gave it and the trouble is said.

A screen that marks a delivery's check Ready also has Shipday asked at once, while the hub tells Shipday of
such checks by itself ("Saying it is ready for pickup").

All of it is kept in the hub's memory only. A hub that restarts asks again and knows nothing of what finished
before the restart. Nothing of a customer is written to the hub's log. What the hub writes onto a check for
Shipday is the exception to "memory only": it is in the order's own log like any tap, and stays. That
Shipday was told a delivery is ready for pickup is one of those things, where the delivery has a check; of a
delivery without one, only the hub's memory knows.

## What Shipday's API cannot do

Read from Shipday's reference (docs.shipday.com/reference) on 2026-11-28. These stay in Shipday's own apps,
whatever is built here, because the API has no call for them:

- the **live map** of the drivers (there is a driver's last place, and a webhook Shipday sets up by hand
  for "priority customers");
- **chat** with a driver;
- putting a driver **on or off shift**, and changing a driver's details;
- **routes and automatic dispatch** and their settings;
- the **texts and the tracking page** Shipday sends the customer;
- **driver pay** and Shipday's reports;
- adding a **proof of delivery** (a photo, a signature).

And one thing the hub cannot use: Shipday can **push** every change of a delivery to an address on the
internet (webhooks). The hub has none without a tunnel, so it asks instead; a change shows within twenty
seconds while the screen is open.

## What comes next

Nothing is under way. What was left out on purpose, and can be built when it is wanted:

- **Telling Shipday when a sent check changes** (a dish more, another address). Shipday's call for changing
  a delivery wants the customer's e-mail address, which a phone order rarely has.
- **Sending by itself**, when a delivery taken at the POS goes to the kitchen. The owner chose the tap.
- **Send to Shipday on the delivery's own check.** The button is on its card on the Deliveries screen.
- **Shipday's drivers in Runs.** The day's runs are the POS's own drivers'.
- **Telling Shipday when the POS's own staff take a bag out.** Out with… says nothing there; Delivered does.

## Never tried for real

This was written from Shipday's reference pages and tested against answers built from the examples on them.
No request has ever been sent to Shipday, and the first press of **Try it** on the real key is the first
real one. What may turn out otherwise:

- **The key's header.** The pages send it as `Authorization: Basic <key>`; their machine-readable part
  names `x-api-key`. The hub sends both.
- **Times.** The pages say the times are UTC and show them without a zone. If the clock times on the
  screen are off by a few hours, this is why.
- **The number matching** (above).
- **When it is there**: where the id for that call comes from is not written. The hub takes it from the end
  of the delivery's tracking link.
- **What Shipday says of a finished delivery** when asked for it by its number.
- **Giving a delivery to a driver and taking it back.** The pages give the two calls and one example answer
  each. They do not say when Shipday refuses (a driver who is off shift, a delivery a driver has accepted
  or started), what it answers then, or where a delivery stands right after it was given: the screen shows
  whatever Shipday's list says. The first time, do it with one delivery and look at it in Shipday's own app
  too.
- **Marking a delivery.** The page gives the call, the six words and one example answer. It does not say
  which word may follow which, whether a delivery nobody has can be marked, whether a mark can be taken
  back, what Shipday answers when it refuses (the example is an empty answer, so the screen may only say
  "Shipday would not do it."), or whether Shipday texts the customer on a mark that came from here. Delivered
  on a delivery nobody has is the hub's own guess that Shipday lets it through. The
  first time, mark one delivery **Started** (the mark that matters least), look at it in Shipday's own app,
  and only then try Delivered on one that really was.
- **Ready for pickup.** The page gives the call and its one field, and nothing else: not who is told, not
  whether a delivery needs a driver first (the hub sends it for one without), not whether it can be taken
  back, not what a second telling does, and its example of a refusal is an empty answer. Nothing Shipday lists
  of a delivery says afterwards that it was marked, so "told 6:30 PM" on the card means only that Shipday
  answered yes. **The hub sends it by itself from the moment it is updated**, for every delivery whose check
  is marked Ready, also the ones that stand at Ready at that moment. The first evening, mark one delivery's
  check Ready, see that its card on the Deliveries screen says "Ready for pickup · told …" within a few
  seconds, look at that delivery in Shipday's own app, and ask the driver what their phone showed. It also
  stands on the hub finding the right check for a delivery: if the matching does not work with the
  restaurant's account, nothing is told by itself and the button is the way. If drivers are told something
  they should not be, turn **Ready tells Shipday** off under Location and say what happened.
- **Sending a POS delivery.** The page for it lists the fields and one example answer, and nothing else.
  It does not say what Shipday does with a number it already has (the hub therefore reads the list first
  and never sends one twice), whether and when the customer is texted, where the new delivery stands (the
  screen shows whatever the list says), or how it refuses (the example is an empty answer, so the screen may
  only say "Shipday would not take it."). The time it is wanted for is sent as a day and a time of day in
  UTC, as the page asks: if Shipday shows it some hours off, this is why. Whether Shipday's drivers see
  "cash" as money to collect, and read the note "Collect $12.00 at the door", is theirs to say. **The first
  time, send one real delivery**, look at it in Shipday's own app (name, address, phone, dishes, total, how
  it is paid, the time, the pickup address), and ask the customer whether they got a text. With two hubs,
  one unlikely case can still double a delivery: the first hub's answer is lost, Shipday's list does not
  show the delivery yet, and the terminal turns to the other hub within the same minute.
- **The form of the arrival time on the order itself.** One that is not a time is shown as Shipday wrote it
  ("Shipday says 12 min").
- **Shipday moving the check.** It stands on everything above: that the hub finds the right check for a
  delivery, that Shipday's words for picked up and delivered are the ones on its pages, and that a finished
  delivery can be asked after by its number. If the matching does not work with the restaurant's account,
  no check moves, and Out and Delivered are tapped as before. If a check ever moves that should not have,
  turn **Shipday moves the check** off under Location and say what happened: a manager can open a closed
  check again, and Came back takes one back from its driver. The first evening, watch one delivery: its
  check should go Out within a minute or so of the driver's Picked up, and the customer should get no text
  from the POS.

## An older hub, an older app

A hub from before this lists no Shipday key, and the Deliveries screen says nothing of Shipday: nothing
changes. An app from before this on a new hub has no card for the key and shows nothing of Shipday, and the
hub asks Shipday all the same once it has a key.

**The one screen is the app's alone.** No hub has to be updated for it: an app with the one screen reads
the same two lists from the hub that the two screens read. An app from before it, on any hub, still has
Shipday under More and the POS's own deliveries under Deliveries, and its **Delivered** closes the check
without telling Shipday. Terminals of both kinds work side by side.

A hub says to the app what it changes in Shipday when asked, and the app shows a button only for that: on a
hub that reads and does no more there is no button, and the line under the lists says it is done in
Shipday's own app; on a hub that gives deliveries to drivers and does not yet mark them there is no
**Mark…**, and **Delivered** closes the check alone; on one from before ready for pickup there is no
**Ready for pickup**; on one from before sending no card says "Not in Shipday", there is no **Send to
Shipday**, and no **Shipday pickup** under Location. An app from before a button
on a newer hub goes on as it did: one from before sending shows a delivery that another terminal sent like
any other, on its check, and a check's history calls the step `shipday_sent`.

A hub that moves the checks does so whatever app the terminals have: an app from before it shows the check
out with Shipday's driver and closes it like any other, and only lacks the words "Shipday: delivered …", the
"(Shipday)" behind a driver's name and the switch under Location. A hub from before it follows nothing, and
a newer app then shows no switch and says nothing of it.

A hub that tells Shipday of a check marked Ready does so whatever app the terminals have, too: Ready is
marked as ever. An app from before it shows "Ready for pickup · told …" on the card all the same (if it has
the button at all), and lacks the switch **Ready tells Shipday**, the words for it under the lists, and the
line in a check's history, which it shows as `shipday_ready`. Saving **Shipday moves the check** from such an
app leaves the other switch as it stands. A hub from before it tells Shipday only by the button, and a newer
app then shows the first switch alone.

## The calls

What each answers is written down as types (`backend/src/pos/api/answers/shipday.py`), and every test that
reads one holds it to them (`answers.md`). Every call that asks Shipday for something answers with the
picture after it (`shipday`), which is the answer of `GET /shipday` and is declared once
(`ShipdayDeliveries`).

| Call | What it does |
| --- | --- |
| `GET /shipday` | The picture: `on`, `read`, `trouble` (null, or `since_ms`, `reason`, `said`), `eta` (`off`, `on`, `plan`), `can` (what this hub changes in Shipday when asked: `driver`, `status`, `ready`, `send`), `moves_checks` (whether what Shipday says moves the checks), `tells_ready` (whether a check marked Ready tells Shipday by itself), `ready_marks` (true: Ready for pickup marks the delivery's check Ready too), `orders`, `done`, `drivers`. Every delivery has Shipday's `id`, `number` and `state`, its `steps` (what it can be marked as from there, in Shipday's words; none on a finished one), `can_ready` (whether it can be said ready for pickup) and `ready_ms` (when Shipday was told so, by a tap or by the hub itself, as the hub remembers or the delivery's check says; or null), the customer's `name`, `address` and `phone`, its `driver` or null, its times in ms, `eta_ms` or `eta_said`, `total`, `fee`, `tip`, `payment`, `items`, `note`, `tracking`, `scheduled`, and `pos`: the check (`order_id`, `order_no`, `status`, `stage`, `by`: `sent`, `number` or `phone`) or null. And `unsent`: the POS's own deliveries that are not in Shipday, each with `order_id`, `order_no`, `name`, `address`, `phone`, `promised_ms`, `total`, `due`, `items` and `why` (null, or what it lacks: `no_phone`, `no_pickup`); and `pickup`: the restaurant's `name` and `address` as Shipday would be told them. `?looking=true` says a screen shows it. Anyone at a terminal reads it, like the list of orders |
| `POST /shipday/ask` | Asks Shipday now. Not passed on within ten seconds of the last asking (`soon`). 409 `no_key` |
| `POST /shipday/orders/{id}/driver` | `{staff_id, driver_id}`: gives the delivery with Shipday's id `{id}` to that driver. Answers `done`, `sent` (Shipday was asked to), `shown` (its list shows it), why not (`reason`, `said`, and `told`: Shipday's own words) and the picture after it (`shipday`). `reason` when nothing was sent: `not_listed`, `has_driver`, `unsure`, `unknown_driver`, or why Shipday could not be asked first; when it was: `rejected`, `not_found`, or why no answer came. 409 `no_key`, 404 `unknown_staff` |
| `POST /shipday/orders/{id}/driver/back` | `{staff_id, driver_id}`: takes it back from the driver the screen showed it with. The same answer; `reason` when nothing was sent: `not_listed`, `no_driver`, `other_driver`, `on_its_way`, `unsure` |
| `POST /shipday/orders/{id}/status` | `{staff_id, status, was}`: marks it `status` (`STARTED`, `PICKED_UP`, `READY_TO_DELIVER`, `ALREADY_DELIVERED`, `FAILED_DELIVERY`, `INCOMPLETE`), where `was` is the `state` the screen showed. The same answer; `reason` when nothing was sent: `not_listed`, `moved` (it stands elsewhere by now), `not_a_step` (not one of its `steps`). 422 for a word that is none of the six |
| `POST /shipday/orders/{id}/ready` | `{staff_id}`: tells Shipday it is ready for pickup. The same answer, except that `shown` is always false (Shipday's list has no place for it) and `done` is Shipday's own answer; `reason` when nothing was sent: `not_listed`, `on_its_way` (it was picked up), `unsure`. A delivery it was told of has `ready_ms` from then on, and where it has a check, the check is written on (below). `check` is `ready` where the tap marked the delivery's check Ready, else null |
| `POST /shipday/send` | `{staff_id, order_id}`: makes a delivery in Shipday of that check. Answers `done` (Shipday has it), `sent` (it was sent now), `shown`, `id` (Shipday's), `number` (what it went under), why not (`reason`, `said`, `told`) and the picture after it. `reason` with `done`: `already` (Shipday had it under that number; nothing was sent). `reason` when nothing was sent: `not_delivery`, `closed`, `online`, `sent`, `left`, `empty`, `no_phone`, `no_address` (the check is not one to send), `listed` (Shipday has a delivery for it), `no_pickup`, `standby` (this hub stands by), `unsure_sent` (sent within the last three minutes, and no answer came), or why Shipday could not be asked first; when it was sent: `rejected`, or why no answer came. 409 `no_key`, 404 `unknown_staff`, `unknown_order` |
| `GET /settings/shipday` | `moves_checks`, `tells_ready`: whether what Shipday says moves the checks, and whether a check marked Ready tells Shipday its delivery is ready for pickup; each on until a manager says otherwise. `pickup_name`, `pickup_address`: what a manager typed of the restaurant for Shipday, empty where nobody did; `pickup`: what Shipday would be told as it stands; `pickup_default`: what the hub knows anyway (its own name for the restaurant, the delivery fee's address), which stands in for what is empty |
| `PUT /settings/shipday` | Any of the four, a manager's (the Bearer token of Location); one that is left out stays as it stands. Answers as the `GET`. 422 unless a switch is true or false, a name is at most 80 characters and an address at most 200; 503 on a hub that cannot write |
| `PUT` / `DELETE /hub/keys/shipday` | The key, a manager's (`hub-keys.md`) |
| `POST /hub/shipday/try` | A manager's try: asks once, answers like `GET /hub/keys` with `shipday_tried` (`ok`, `reason`, `said`, `orders`, `drivers`, `on_shift`). 409 `no_key` |

`GET /hub/keys` also carries `shipday`: how the asking goes (`on`, `running`, `asked_ms`, `answered_ms`,
`trouble`, `eta`, and how many `orders`, `drivers` and drivers `on_shift` were last listed). No order and no
customer is in it.

The change feed (`GET /live`) says `shipday` when the picture reads differently or the key changed, which
it does after a delivery was given to a driver, taken back, marked, said ready for pickup (by a tap or by
the hub itself) or sent from the POS, and when the Shipday setting is saved. A check the hub moved or wrote on is in the
feed like any check that changed.

**What the hub writes onto a check** (`pos.shipday.follow`, `pos.shipday.ready`, `pos.shipday.send`), as operations of the
order's own log by the device `shipday`, each with a fixed id so that it is written once:

| Operation | Id, after the order's | What it sets |
| --- | --- | --- |
| Out | `shipday-out-{delivery}-{driver}` | `stage: out`, `driver` (Shipday's name for them, or "Shipday driver"), `driver_id` (`shipday:{driver}`), `out_at`, `by: Shipday`, `shipday` |
| Delivered | `shipday-delivered-{delivery}`, then `shipday-closed-{delivery}` (a `close`) | `stage: picked_up`, `by: Shipday`, `shipday` |
| What Shipday said, the check left as it is | `shipday-said-{delivery}-{word}` | `shipday`, `by: Shipday` |
| Shipday was told it is ready for pickup | `shipday-ready-{delivery}` | `shipday_ready`, and `by`: Shipday where the hub told it by itself, else who tapped the button; with a person's tap on a check that is still cooking also `stage: ready` |
| The check was sent to Shipday | `shipday-sent` | `shipday_sent`, and `by`: who tapped Send to Shipday, or Shipday where the hub found the delivery on Shipday's list |

`shipday` is an order field of its own: `{id, number, state, at_ms}`, Shipday's id and number for the
delivery, its word (`PICKED_UP`, `ALREADY_DELIVERED`, `FAILED_DELIVERY`, `INCOMPLETE`) and the moment the
check keeps for it. Only the hub writes it: one a screen sends is dropped at the door. The hub's own
`Notifier` is not told of these operations, which is why no text goes out. A check's history
(`GET /orders/{id}/history`) has a step `shipday` (`state`, `said_ms`) where the field changed and the
stage did not.

`shipday_ready` is another: `{id, at_ms, auto}`, Shipday's id for the delivery, when Shipday answered that it
is ready for pickup, and whether the hub told it by itself (`auto`) or a person tapped the button. Only the
hub writes it, after Shipday answered yes; one a screen sends is dropped at the door. It is how a hub that
restarted, and the location's other hub, know not to tell Shipday again, and `ready_ms` in the picture is
read from it. The history has a step `shipday_ready` (`auto`, `told_ms`) for it.

`shipday_sent` is the third: `{id, number, at_ms, found}`, Shipday's id for the delivery it made (null where
its answer named none), the number the check was sent under, when, and `found`: the hub read the delivery
off Shipday's list under the check's number and does not know who sent it (the location's other hub did, or
this one restarted before it could write). Only the hub writes it; one a screen sends is dropped at the
door. A check that has it is never offered or sent again. The history has a step `shipday_sent` (`number`,
`sent_ms`, `found`) for it.

**The number a check is sent under** (`number_for` in `pos.shipday.send`): the check's number on the POS, a
dash, and four characters made from the order's id (the first four bytes of its SHA-256, each taken from
`23456789ABCDEFGHJKLMNPQRSTUVWXYZ`), "14-K7QD"; "POS-K7QD" for a check without a number. The same check
always has the same one. After every asking Shipday answered, the hub writes `shipday_sent` on every check
whose delivery it finds under that number and that does not say so yet (`note_sent`).

**The hub's own telling** (`tell_ready` in `pos.api.shipday`, `ready_by_itself` in the board) runs after
every asking Shipday answered, on the list that asking read: for each delivery with `can_ready`, whose check
(`pos`) is open at stage `ready`, while `tells_ready` is on and the hub's database takes writes. Operations a
screen stores that set a delivery's `stage` to `ready` bring the next asking forward (`mark_ready`).

What the hub asks of Shipday for the four changes: `PUT /orders/assign/{orderId}/{carrierId}` and
`PUT /orders/unassign/{orderId}`, with nothing in them, `PUT /orders/{orderId}/status` with
`{"status": "PICKED_UP"}`, and `PUT /orders/{orderId}/meta` with `{"readyToPickup": true}`. The last is the
same call whether a person tapped or the hub tells by itself.

And for a delivery sent from the POS, `POST /orders` with, by Shipday's names: `orderNumber`,
`customerName`, `customerAddress`, `customerPhoneNumber` (as +1 and ten digits), `restaurantName`,
`restaurantAddress`, `orderSource` ("POS"), `orderItem` (each `name`, `quantity`, `unitPrice`), `tax`,
`totalOrderCost`, `paymentMethod` (`cash` or `credit_card`), and where the check has them `deliveryFee`,
`discountAmount`, `deliveryInstruction`, `expectedDeliveryDate` and `expectedDeliveryTime` (UTC). Nothing
else leaves the building with it, and the hub's log names the check's number for Shipday, Shipday's id and
who sent it: never the customer.

The code: `backend/src/pos/shipday/` (`client.py` asks, `read.py` reads what comes back, `match.py` finds the
check, `board.py` keeps the picture and paces the asking, `follow.py` says what a check is to be made to
say, `ready.py` what is written on a check that Shipday was told of, `send.py` which check can be sent, under
which number and with what) and `backend/src/pos/api/shipday.py`
(the calls, `follow`, which writes what Shipday says after every asking that was answered, `tell_ready`,
which tells Shipday of the checks marked Ready, and `send_one`, which sends a check a person asked for); in
the app `lib/shipday.dart`, `lib/delivery_board.dart` (`deliveryBoardOf`: the POS's deliveries and Shipday's
put together, every delivery once), `lib/screens/deliveries_screen.dart` (the one screen),
`lib/screens/shipday_pickers.dart` (who takes it, and what it is marked as), the card in
`lib/screens/hub_keys/card.dart`,
the two switches and the Shipday pickup row in `lib/screens/location_settings/to_go.dart` with
`lib/screens/shipday_pickup_dialog.dart`, and `Order.shipdaySays` wherever a delivery's check is shown. The tests ask a pretend Shipday
(`backend/tests/shipday/fake.py`).
