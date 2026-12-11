# Orders from the old DOS POS

The restaurant's old POS runs on DOS 5.0 terminals that share one database file over NetWare Lite 1.1. The
plan is that those terminals stay the place orders are rung in for now. The hub reads the shared file and
puts every order on this POS as a check of its own, and **this POS prints every ticket**. The old POS stops
printing.

**Status, 11 December 2026.** Three of the four parts are written and tested: the cable from the old network
to the hub ([The cable](#the-cable)), reading the old POS's order file (`backend/src/pos/oldpos/reader.py`)
and turning each order into a check here (`backend/src/pos/oldpos/place.py`, tests in
`backend/tests/oldpos/`). A whole real day, 23 April 2026, was run through all three: see
[A real day](#a-real-day). How the old POS itself opens the file was read out of its programs, and the cable
is built to that: see [How the old POS uses its file](#how-the-old-pos-uses-its-file). What is left is the
watcher that stores what the reader finds, and a trial beside the real POS. See
[What is not built](#what-is-not-built).

## The old file is never written

The hub only ever reads a **copy** of the shared file. The old POS's own file is not opened for writing,
locked or changed in any way. If the bridge stops, the old POS goes on as it does today. Only its tickets
stop, because they come from this POS. See [When the bridge stops](#when-the-bridge-stops).

## How the hub reaches the file

NetWare Lite shares files over IPX with its own protocol. No modern operating system can open such a share:
it is not SMB, and the NetWare emulators (mars_nwe and its kind) speak NetWare's server protocol, which
NetWare Lite does not use. So the file is read by a DOS PC that is already on the share, and that PC hands
what it reads to the hub. Mike chose the serial cable on 10 December 2026. The ways:

| Way | What it takes | For | Against |
| --- | --- | --- | --- |
| **Serial cable** | A DOS PC logged into the share, a null-modem cable to a USB serial adapter on the hub, and a small program on the DOS PC that sends the records that changed | Nothing on the network changes | One more cable, and a program to write for DOS: a whole copy of the file each time is too slow (half a minute at 115,200 baud) |
| **The LAN, with mTCP** | The same DOS PC with a packet driver shim (ODIPKT) so that IPX and TCP/IP share its card, and mTCP's FTP or HTTP tools sending the file to the hub | No extra cable | Two network stacks in 640 KB on one card: fiddly to set up, harder to fix at 7 pm on a Friday |
| **Capture the printers** | A small box in place of each kitchen printer that passes the ticket text to the hub | The database format never matters | The hub sees tickets, not orders: no prices, no table moves, voids only as the old POS prints them |

The relay PC is a spare machine, not one of the terminals: DOS runs one program at a time, and a terminal
runs the POS.

## What the hub does with an order

`pos.oldpos.place.ops_for` takes one order as the old POS holds it (`OldOrder`: its number, table or to-go,
server, the customer's name and number, its dishes) and what the hub holds of that order already. It
gives the operations that make the two agree. So each read of the file adds only what changed:

- **A new order** becomes a check: a table's order (`dine_in`, with its table and server) or a to-go one. It is
  sent to the kitchen at once. Its number on the old POS and the business day it was read are kept on it
  (`old_pos`), because the old POS's numbers start again.
- **A dish rung later** is added and sent by itself, as a second ticket.
- **A dish voided on the old POS, or gone from its order,** is voided here, and the void ticket prints if the
  kitchen had it.
- **A changed table, guest count or name** is set. **A voided order** is voided.
- **The same file read again** changes nothing.

**The dishes are found by their codes.** The menu here already uses the old POS's numbers as its dish codes
(C13, 801, K21), so nothing is matched by name (docs/original-pos.md). The modifiers are found by the kitchen
label the old POS printed: `XXXhot`, `NO MSG`, `NO BROCOL` (broccoli with the one-tap NO). So the ticket here
reads as the old POS's did, under the Chinese name. A modifier the dish does not offer goes on the dish's
note as the old POS printed it. A dish the menu does not have goes on **as written**, under the old POS's
name. Nothing is left off.

**The price is the old POS's.** The guest is charged there, so each dish carries the price the old POS rang.
The menu's own price is kept beside it when the two differ.

## The order file

The old POS is a program of its own (Microsoft C, 1990), and its files are its own format, not dBase or
Btrieve. A day's orders are one file named by the date, `042326` for 23 April 2026, in fixed records of 2,384
bytes: record `n` is order number `n`, a 512-byte head (kind, totals, payments, name, phone, server, table)
and 52 dishes of 36 bytes (price, how many, the dish's code, two modifiers, sent, deleted, printers). Mike
worked the layout out from the bytes against the old POS's screens; the offsets the hub reads are at the
top of `reader.py`. The names of the modifiers, and of dishes the menu here does not have, come from the old
POS's `MENU.DAT` (records of 200 bytes: code, name).

Three things the reader goes by:

- **Only what was sent.** A dish comes over once the old POS marks it sent. An order still being rung, and
  one held for a later time, come over when the old POS itself sends them.
- **A dish's place in the record is its identity.** A deleted dish keeps its place (blanked and marked), so
  the third dish of an order stays the third. This holds in the one day's file there is. It has not been
  watched on a file while it changes.
- **A record caught half written is left out.** The copy is made while terminals write. A record whose
  dishes do not add up to its subtotal, or whose number is not its place, waits for the next copy.

## How the old POS uses its file

The old POS is WellGin Sci. & Tech.'s V.3.1. Mike's backup of its disks has its programs, and how they open
the day's file was read out of them (disassembled: `DEAL.EXE` takes the orders, `DINE.EXE` is the menu each
terminal starts in, `REPORT.EXE` is the management side). This is what the cable is built to.

**Where the file is.** The server PC (`MAIN`) shares its `C:` drive as `CDRIVE`. Each terminal starts with
`net login`, `net map g: cdrive`, `net time`, then `g:`, `cd \wellgin` and `dine`. The programs name the day's
file by the date alone, so it is `G:\WELLGIN\042326` on a terminal.

**The day.** `DINE.EXE` names the file by the date when it starts. Before 6 in the morning it stays on the day
it was on. The first terminal to start on a new day makes the new file and clears the table layout and the
spooled tickets.

**Every use opens the file and closes it again.** Nothing holds it open between two things:

| What the POS does | How it opens the file | When the file cannot be opened |
| --- | --- | --- |
| Takes the number of a new order (`DEAL.EXE`): the file's length gives the number, and the new record is written | Read and write, shared (deny none), inside a lock: `\WELL\PICTURE.MAS` opened for itself alone | Tries again at once, for ever, holding the lock |
| Saves an order (`DEAL.EXE`): writes its one record | Write, **for itself alone** (deny all) | Tries again at once, for ever |
| Reads an order (`DEAL.EXE`) | Read, shared (deny none) | Tries again at once, for ever |
| Counts and reads the day for the reports (`REPORT.EXE`) | Read and write, for itself alone | Tries again at once, for ever |
| Makes the new day's file (`DINE.EXE`) | Read and write, for itself alone | Goes on without it |

In these programs every opening of the day's file names a sharing mode. None is DOS's "compatibility" mode,
the one that would put DOS's "Abort, Retry, Fail?" on a terminal when it meets a shared reader.

**What follows from it:**

- **Whoever has the file open stops every terminal's saves for exactly that long.** A terminal that saves
  while another program holds the file spins on the opening and does nothing else. Between terminals that
  lasts milliseconds and nobody sees it.
- **A copy of the whole file holds it for the whole copy**, and a copy that stalls (a wireless adapter whose
  DOS driver hangs) holds it until that PC is restarted. That is the freeze the earlier copying caused.
- **A reader that opens shared, reads an order or two and closes** is to the POS what another terminal is:
  taking a number is not held up at all, and a save waits the milliseconds until the reader has closed.
- **The POS has no time limit anywhere.** A reader that dies with the file open would hold every save until
  the server lets go of the file. The relay's file is open for milliseconds at a time, which makes that
  unlikely, not impossible: [the relay's README](../infra/hub/oldpos-relay/README.md) has the trial for it.
- **A day holds 900 orders at most.** A terminal that takes a number past that never comes back from it.
- **`FH.EXE` renumbers a day's orders** (it closes up the empty ones). Nothing runs it by itself, and it warns
  when started. If it is ever run on the day in service, the numbers the hub knows the checks by no longer
  hold: the watcher has to stop and say so when a day's file gets shorter, not make the checks follow.

## A real day

The file of 23 April 2026 has 115 records. In all 114 orders the dishes add up to the order's subtotal, to
the cent, which is the check that the layout is read right. Run through the reader and `ops_for` against
the restaurant's menu:

- 107 orders became checks (44 tables, 63 to go), with 356 dishes. Seven had nothing sent.
- 310 dishes were found on the menu by their code. 46 went on as written, under the old POS's name and
  at the station the old POS printed them: 33 drinks the menu sells under the printed list's names (Mai Tai,
  Bud Light, the wines by the glass: `original-pos.md` says why they were not taken), 7 Open Drinks, the
  K53 and K55 rolls and Y01 pancake the menu has under other codes, and the sauces that are sold in sizes
  here. They print, but a table of old code to dish here would put them on the check as the real dish.
- Every modifier was placed: on the dish's own groups by the old POS's label, the rice and the soup of a
  dish by the website menu's names for them (`place.SAME`).
- One price differs from the menu's: R01 Can Soda, 2.00 on the old POS and 1.95 here. The old POS's stands.
- Reading the same file a second time gave nothing to do, for every order.

## The cable

Copying the file is what used to freeze the old POS: a copy holds the file for the whole copy, and a terminal
that saves an order waits for as long as the file is held
([How the old POS uses its file](#how-the-old-pos-uses-its-file)). So nothing copies the file. `RELAY.EXE`
(`infra/hub/oldpos-relay/`, a 16 KB DOS program with no driver) runs on a PC of the old network. It watches
the folder's listing, which opens nothing; after the POS has written it opens the file read-only and shared,
reads two orders, and closes it, within milliseconds; and it sends each order that is new or changed down
the serial cable, with the file closed. The hub's end (`backend/src/pos/oldpos/cable.py`,
`python -m pos.oldpos.cable /dev/ttyUSB0`) checks every frame by its checksum, asks again for a damaged one,
and keeps a mirror of the day's file that the reader reads as it reads the file itself. When the two ends
ever disagree about what the hub holds (a restart, a new day), the relay sends everything again.

Tried in DOSBox on the real file of 23 April: a new order was at the hub 0.7 seconds after it was written,
a dish added to an open order 1.8 seconds after. At 38,400 baud a usual order takes 0.2 seconds on the cable.
The setting up, the settings and the first run beside the real POS are in `infra/hub/oldpos-relay/README.md`.

## What is not built

1. **A trial beside the real POS.** The cable's two ends are written and were tried against each other in
   an emulator ([The cable](#the-cable)). They have not run beside the old POS. The first run is after
   closing, and it includes switching the relay PC off while orders are rung: the steps are in the relay's
   README.
2. **The watcher on the hub**: when the mirror changes it reads the orders that changed, runs `ops_for` on
   each and stores the result like a screen's operations, so the screens hear of it and the tickets print
   (`pos.api.owed`, as for online orders). It stops and says so when a day's file gets shorter. It also needs
   a `hubctl oldpos status` that says when the relay was last heard, and its `busy` and `late` counts.
3. **Turning off the old POS's printing**: it is pointed at a port with nothing on it (`NUL`, or an unused
   LPT). Whether the old POS still marks a dish sent when its printer is gone has to be tried on site.
4. **The dishes that go on as written** (above): a table from the old POS's code to the dish here.

Paying and closing stay on the old POS. The checks here are for the kitchen and the screens. The reader
knows when the old POS has an order paid; whether the check here should close then, so that the reports
here count those sales, is still to be decided.

## When the bridge stops

The watcher (still to build) should say so on every screen when no copy has come for a minute while the old POS is open. The way back
is to point the old POS's printing at its printers again. That is the reason to keep its printer settings
written down before they are changed.
