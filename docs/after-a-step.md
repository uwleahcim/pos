# After a step: what the hub still owes for it

A step of an order is two things. The log takes it. Then the hub does what the step calls for: the kitchen's
tickets are made, the customer of a to-go order is texted that it is ready, a party follows its check to the
table it was merged into. Since 7 December 2026 the second half is written down with the first, and done
whatever comes between.

## What went wrong before

The second half came after the first, in the same call, and nothing said that it was still to come.

- **A call that failed in between.** The log has the fire. Making the ticket fails: the database is away for
  a moment, the queue of print jobs cannot be written. The screen is told 500 and sends the fire again, and
  the hub answers that it has it already and that there is nothing new. The check says the dish went to the
  kitchen. No ticket was ever printed.
- **A hub that stopped in between** (a power cut, a crash). The same, with nobody told anything.
- **Seven places stored steps** (a screen's operations, an online order as it arrives and as it changes,
  three of Shipday's, the guest display), and each did by hand what it took to follow from its own: the
  tickets and the texts, the tickets alone, or nothing.

## What there is now

- **Whoever stores a step says what follows it**: `store.append(ops, owes=...)`. The log writes that down
  with the batch, in the same transaction (the table `ops_owed`, migration 8; the in-memory store keeps it
  beside its operations). There is no moment at which the log has a batch and nothing says what is owed
  for it.
- **One place does it**: `pos.api.owed.follow(app, accepted, owes)`. The screens are told (the change
  feed), the tickets are made, the text goes out, and what was written down is struck out. On a hub that
  works, a row lives for the moment between the two, and the table is empty.
- **What is still written down later was left undone, and is made up** (`catch_up`): every five seconds for
  as long as the API runs, and so at once when a hub starts again. A batch is left to the call that stored
  it for ten seconds first.

What can be owed:

| `owes` | What is done | Done twice |
| --- | --- | --- |
| `TICKETS` | The kitchen's tickets and slips for the batch (`PrintService.on_ops`) | Prints nothing twice: a print job has the id of the operation it is for, and the print jobs take an id once |
| `TEXTS` | The text to the customer of a to-go order (`Notifier.on_ops`) | Made up only for ten minutes after the step: nobody is told an order is ready an hour after it was |
| `MERGES` | A party seated on a check that was merged sits on the check that was kept (`follow_merges`) | Ends at the same check |

## What a ticket that is made late says

It is made as the call makes it: on the order as it stood when the batch was stored (`as_it_stood`).

- **A dish sent since is not taken for one this batch sent.** A second dish was rung in and fired after the
  fire that was left, and its ticket was made with the first dish counting as sent. Read as the log stands
  now, the second fire would seem to have sent both, and the first dish would print nowhere.
- **A dish voided since is left off**, and a check voided whole since prints nothing.
- **One made more than ten minutes after its step is headed as late**, with the time the step was taken,
  the way a ticket is that comes from a screen that had no hub: the paper says by itself that it is not
  from this minute. One made seconds late looks like any other.
- A check that changed tables since prints with the table it had; the slip headed MOVED, where the location
  prints one, was made by the step that moved it.

## Two screens at once

The call that stored a batch reads the order the same way, as it stood when its batch was stored, and not
as the log stands a moment later (since the shift test of 2026-12-25). Two screens can press **Ready** on
one to-go order, or **Send** on one check, in the same instant: the log takes both steps, and only then
does each call go on to what follows its own. Read as the log stood by then, each call found that the
other's step had already made the order ready, or sent its dishes. So neither texted the customer (one
order in ten when two screens were made to press together), and neither printed the ticket (one in 170),
while both screens showed the order as ready, or its dishes as sent. Now the call whose step the log took
first tells the customer and prints the ticket, and the other finds it done. `tests/test_owed.py` holds
both.

## What the person at the screen sees

Nothing new on a hub that works. After a failure between the two halves: the fire's ticket comes out some
ten to fifteen seconds late, or as the hub comes back. The call that failed is answered 500 as before, and
the screen sends the step again as before; the answer to that is still "nothing new".

## When it goes on failing

A batch that fails when it is taken up is said in the log with its order (`after a step: try 2 failed,
order ...`) and tried again after 5 seconds, then 10, 20, and so on up to every 5 minutes. It keeps no
other batch waiting. One that is still owed after 12 hours is given up, with a line in the log that names
the order: its dishes were made or not long ago.

```
sudo hubctl logs api | grep 'after a step'
```

- `done 12 s late, order o-..., ['merges', 'tickets', 'texts'] (1 print jobs, 0 texts)`: something was
  left, and was made up.
- `try 3 failed`: it is still failing. The line above it in the log says on what.
- `given up after 12 hours`: it was never made.

## Two hubs

The table reaches the standby with everything else. A standby hub looks too and takes nothing up (that is a
write, which it is refused): what its primary has in hand is its primary's. A standby that is promoted finds
what the hub before it left, and does it. A database the migration has not reached yet (a standby updated
before its primary, then promoted) has no table: nothing is written down there, and a step is followed by
the call that stored it or not at all, as before the migration (`PgOpStore._has_owed`).

## For whoever changes this

- `backend/src/pos/api/owed.py`: `follow`, `catch_up`, `as_it_stood`, `watch_owed`, and the times
  (`GRACE_MS`, `LOOK_SECONDS`, `TEXT_FRESH_MS`, `TOO_OLD_MS`).
- `backend/src/pos/sync/oplog.py` and `pgstore.py`: `append(ops, owes)`, `settled`, `owed`, `take_up`, the
  same in both stores; `backend/src/pos/migrations/m008_what_is_owed.py`.
- **A new place that stores a step** passes `owes=` (an empty one where nothing follows) and hands what was
  stored to `follow`. `backend/tests/test_owed.py` fails for an `append` in `pos.api` that does not, and for
  a call to `on_ops` anywhere but in `owed.py`.
- **A new thing that follows a step** is a new word beside `TICKETS`, `TEXTS` and `MERGES`, done in `_do`.
  It must stand being done twice, or say for how long it is still worth doing.
- Tests: `backend/tests/test_owed.py` (both stores; the failure as it happened; a hub that stopped; nothing
  twice; a dish sent or voided since; the text; the hub looking by itself) and
  `backend/tests/migrations/test_m008_what_is_owed.py`.

## What this does not do

- **A text is not held to once.** A hub that died in the instant between sending a text and striking the
  batch out sends it again when it is back within ten minutes. Tickets cannot print twice this way.
- **The screen is not told that a ticket is late.** The call is answered as before.
- **A batch that was given up is only in the log**, not on a screen.
- The other things a call does after the log took a step (Shipday is asked sooner when a delivery is marked
  Ready) are not owed: the hub's own round does them a moment later anyway.
