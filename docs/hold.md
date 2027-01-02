# Holding a dish back from a fire

The owner's ask, 2026-12-01, in his words:

> On the order page list, allow option to temporary hold individual lines/items to prevent from firing
> (even if they are part of the current course to be fired). The hold is removed once other items are
> fired. Make it one of the options to drag into (in addition to move, comp, take off/void).

A table orders its entrees together, and one guest is still at the bar. The server keeps that guest's dish
back, fires the rest, and sends the one dish when the guest sits down. Nothing is taken off the check and
nothing is rung in again.

"On hold" is this, and only this: **one dish, kept back by hand.** It is not a course that has not been
fired yet (the check calls that course "held"), and it is not a to-go order sent ahead of its time, whose
tickets the hub keeps until the kitchen should start. Those work as they did.

## On the check

**Hold a dish by its name** until it lifts, as for moving it. Places to let go show at the foot of the
check: **Move**, **Seat**, **Hold**, **Comp** and **Void**. Let go over **Hold**.

- With several dishes in hand (tap the others with a second finger), Hold says how many it takes: "Hold 2".
  It takes the dishes the kitchen was not sent. A dish the kitchen already has cannot be kept back, so it
  is left as it is, and with only such dishes in hand there is no Hold at all.
- Nothing is asked: no reason, no PIN. A hold costs nobody anything.
- The dish is **marked on its quantity box**: the box turns amber and carries a pause mark on its corner.
  Where the dish said "not sent yet" under its name, it says "on hold" in the same place. The mark takes
  no room, so no dish moves when a hold comes or goes (`nothing-shifts.md`).
- **To let it go by hand**, pick it up again: the place reads **Unhold** once every dish it would take is
  on hold already. Let go there and the dish goes with the next fire like any other.
- A to-go order has no Hold. It is sent whole, for its bag.
- A bar tab has Hold like a table's check, though it has no courses (`location-settings.md`, "Only a
  table's check is coursed"): one dish kept back by hand is not coursing.
- A hub older than holds is offered none: it would send the dish all the same.

## What a fire does

- **A fire never sends a dish on hold.** Not the fire of its own course, and not "Fire everything".
- **Once a fire sent other dishes, every hold on the check is over**, whichever course that fire was for
  (the owner's choice, 2026-12-01: "Yes, at any fire"). A held entree is free as soon as the appetizers
  fire, and goes out with the other entrees. A dish that was left behind by the fire of its own course
  goes with the fire after.
- A fire that sent nothing leaves the holds as they are: no other dish was fired. The screen offers no
  such fire, but two screens can fire the same course at the same moment, and the second of them sends
  nothing.
- A dish on hold keeps its hold while it is changed: another quantity, a note, another course, another
  place on the check, other choices (an edit takes the dish off and puts the changed one on, still on
  hold).
- A dish moved to another table's check (`moves.md`) arrives there not on hold: that check has its own
  fires.

The **Fire** button counts what a fire would send, so dishes on hold are not in its number, and a course
with nothing but dishes on hold is not on its menu. While some dishes are on hold the menu's first line
says so: "2 on hold stay back". Once the dishes on hold are all that is left to send, the button reads
"Fire (2 on hold)" and its menu sends them: "Fire the 2 on hold" takes their holds off and fires.

The **check's history** (`check-history.md`) says who put a dish on hold ("Put on hold"), who took a hold
off by hand ("Hold taken off"), and under each send which dishes it left behind ("On hold, not sent:
2 × Egg roll"). A hold that a fire ended is not a step of its own: the send above it says it.

On the **floor map**, a dish that a fire left behind makes its table "Dishes not sent" (`location-settings.md`,
"Table timers"), counted from that fire and not from when the dish was rung in: until then nobody had
forgotten it. So a dish kept back and then forgotten turns its table amber, then red.

## On the wire

- A dish is put on hold with the operation that changes any line: `set_line {line_id, on_hold: true}`, and
  let go with `on_hold: false`. Only `true` is a hold. The screen sends `by` and `by_id` with it, for the
  history.
- `GET /orders/{id}` says `on_hold` on each line: true only for a dish on the check that the kitchen was
  not sent.
- `GET /orders/{id}/check` says `"on_hold": true` on a hub that keeps holds. The screen offers Hold only
  then.
- `GET /orders/{id}/history`: a `changed` step with `{field: "on_hold", was, now}`, and `held_back` on a
  `sent` step.

## Rules for code

- **The hub decides.** The rule is in `apply` of `backend/src/pos/sync/oplog.py` (`fire` and `set_line`),
  so every replica reads the same log the same way, and what prints follows from it: tickets are made from
  what a fire changed. `apps/pos_app/lib/local_order.dart` lays the same rule over a read for the
  operations this screen has not seen answered yet; change the two together.
- **Nothing prints twice.** The log is read in the order of its stamps. A hold stamped before a fire that
  already sent the dish would be read ahead of that fire: the dish would count as not sent, and the next
  fire would print it again. So the hub leaves `on_hold` out of a `set_line` that arrives for a dish it
  already has as sent (`backend/src/pos/orders/on_hold.py`); the rest of the operation is kept and nothing
  is refused. A batch with a hold or a fire in it is taken one at a time for the same reason.
- **One tap that fires two courses holds again in between.** The first fire ends every hold, so the second
  would send what is on hold in its course. The one tap there is ("Same round again" of drinks that went in two
  courses, `round-again.md`) puts such a dish on hold again before the second: `_OrderRounds._firesOf`.
- **A new word for a hold on a screen takes no room of its own.** The mark stands on the quantity box.
  Do not add a line under the dish for it: another screen's fire ends a hold, and the dishes below would
  move by themselves.
- Tests: `backend/tests/orders/test_on_hold.py`, `apps/pos_app/test/hold_test.dart`. The convergence
  simulator (`pos.sync.simulate`) puts dishes on hold too.
