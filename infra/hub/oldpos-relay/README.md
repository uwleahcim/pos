# RELAY.EXE: the old POS's orders, down a serial cable

A DOS program for one PC on the old POS's network. It reads the day's order file off the shared folder and
sends every order that is new or changed out of a COM port to the hub, where the `oldpos` service listens
(`hubctl oldpos on`; `backend/src/pos/oldpos/cable.py`). What the hub does with the orders is in
[docs/old-pos-orders.md](../../../docs/old-pos-orders.md).

`RELAY.EXE` here is built from `relay.c` with `build.sh` (Open Watcom 2, 8086 code: it runs on any PC that
runs DOS 5). It is 16 KB, loads no driver and hooks no interrupt.

## What the old POS does with its file

This is read out of the old POS's own programs (WellGin V3.1: `DEAL.EXE`, `DINE.EXE`, `REPORT.EXE`), from a
backup of its disks. [docs/old-pos-orders.md](../../../docs/old-pos-orders.md#how-the-old-pos-uses-its-file)
has the whole of it. What matters here:

- The POS **opens the day's file for each thing it does and closes it again**. Nothing keeps it open.
- **Saving an order opens the file for the terminal alone**, and that opening is **tried over and over, with no
  pause and no limit, until it succeeds**. Taking a new order's number opens it shared, and tries again the
  same way.
- So while anything else has the file open, a terminal that saves **stands still for exactly as long as the
  file is held**. That is what a copy of the file did to it: a copy holds the file for the whole copy, and a
  copy that stalls holds it for good.
- The POS never opens the file in DOS's "compatibility" mode, so a shared reader cannot put DOS's "Abort,
  Retry, Fail?" on a terminal's screen.

## It stays out of the old POS's way

The relay is one more program that opens the file for an instant, as the terminals do to each other all day:

- **It never writes.** The file is opened read-only.
- **It opens the file shared** (`deny none`). A terminal taking an order's number is not held up at all. A
  terminal saving an order waits until the relay has closed, as it waits for another terminal's save.
- **It holds the file for milliseconds.** One opening reads two orders (about 5 KB) and closes. The whole
  file is never read in one go, and nothing is sent down the cable while the file is open.
- **It mostly does not open the file at all.** A few times a second it looks at the folder's listing for the
  file's size and time, which opens nothing. It reads the open orders after the POS has written. In case the
  listing ever fails to say so, it reads them again every 30 seconds, and every order every 5 minutes.
- **It gives way.** If the file cannot be opened, the POS has it: it waits a second. The count of those
  times is on its screen (`busy`) and in the hub's status.
- **It opens nothing else.** `\WELL\PICTURE.MAS` is the POS's own lock, and the relay never touches it.
- **It does not read while the hub is silent.** With the cable pulled it only says hello every 2 seconds.

**What can still go wrong** is the relay PC dying in the milliseconds it has the file open: its power cut,
or its network cable pulled. The server may then keep the file open in its name, and a terminal that saves
would stand still. Whether NetWare Lite lets go of the file by itself is not known. Starting the relay PC
again (it logs in again) or restarting the server PC should free it. This is tried on purpose in
[the first run](#the-first-run-is-after-closing).

## Setting up

The old terminals start like this (their `START.BAT` and `AUTOEXEC.BAT` in the backup): `net login gin`,
`net map g: cdrive`, `net time`, `g:`, `cd \wellgin`, `dine Gin`. `CDRIVE` is the server PC's `C:` drive, so
the day's files (`042326`) are in `G:\WELLGIN`.

1. **The PC.** A spare PC that starts like a terminal and never runs `dine`. Not one of the terminals.
2. **A login for it.** On the server PC, in NetWare Lite's `NET` program, add a user (`RELAY`). If `NET` lets
   a user's rights to `CDRIVE` be set, give this one **READ**: then the server itself refuses it any write.
   Check that the server has a connection to spare for one more PC (its "connections" setting): if it has
   none, a terminal that starts later is the one left out.
3. **The cable.** A null-modem cable from its COM port to a USB serial adapter on the hub. Three wires are
   enough (TX, RX, ground); no flow control is used.
4. **Its `AUTOEXEC.BAT`**, after the network drivers a terminal loads (`LSL`, the card's driver, `IPXODI A`,
   `CLIENT`):

   ```
   net login relay
   net map g: cdrive
   net time
   RELAY G:\WELLGIN
   ```

   `net time` sets the PC's clock from the server, and the day's file is found by the date. The defaults are
   COM1 at 38,400 baud. `RELAY G:\WELLGIN COM=2 BAUD=115200` picks another port and speed. Esc stops it.
5. **On the hub**, once: the old POS's `MENU.DAT`, copied off the server PC by hand (a floppy, or any copy
   made while the POS is closed), and the port the cable is on, at the relay's speed:

   ```
   sudo hubctl oldpos menu MENU.DAT
   ls /dev/serial/by-id
   sudo hubctl oldpos on /dev/serial/by-id/<the adapter> 38400
   sudo hubctl oldpos status
   ```

   `status` says when the relay was last heard, how many orders the day has, and the relay's `busy` and
   `late` counts.

The relay's one line on the screen says how things stand:

```
042326  orders 114 to send 0 sent 231 hub ok busy 0 late 0 errors 0
```

- `hub SILENT`: nothing answers on the cable.
- `busy`: the times the file could not be opened because the POS had it. Some in a service is as it should
  be.
- `late`: orders that had changed and that only a slow sweep found. One now and then is a paid order that
  was changed afterwards. A number that climbs through a service means the folder's listing is not saying
  when the POS writes: start the relay with `HOT=5`.

| Setting | Default | What it is |
| --- | --- | --- |
| `COM=` | 1 | The COM port, 1 to 4 |
| `BAUD=` | 38400 | 300 to 115200. A usual order takes 0.2 s at 38,400 |
| `PER=` | 2 | Orders read each time the file is opened, 1 to 8. Fewer holds the file for less time, more often |
| `GAP=` | 4 | Clock ticks (1/18 s) between looks at the folder |
| `HOT=` | 30 | Seconds between slow sweeps of the open orders, whether the POS wrote or not |
| `ALL=` | 300 | Seconds between slow sweeps of every order |
| `FILE=` | the day's | Another file than the day's, for a trial |

**The day.** The file is named by the date. After midnight the old POS stays on the day it was on until 6 in
the morning, so until then the relay reads yesterday's file while there is none for today.

## The first run is after closing

None of this has run beside the real POS. Before it is trusted with a service, with nobody waiting on food:

1. Start the relay and the hub's end (`sudo hubctl oldpos on ...`). The whole day's orders arrive, a minute
   at most. They become checks on the screens and **print nothing**: the kitchen had them from the old POS.
   `sudo hubctl oldpos status` says how many there were.
2. Ring orders on two terminals as fast as they go, new ones and dishes added to open ones. The terminals
   should feel as they always do, and each order's ticket comes out of this POS's printers a second or two
   later. `busy` may count a few, `late` should stay at 0.
3. **Pull the relay PC's network cable** while ringing. The terminals should go on saving.
4. **Switch the relay PC off** while ringing, a few times. The terminals should go on saving. If one ever
   stands still on a save, switch the relay PC on again and note how long it took to come back: that is
   the answer to [what can still go wrong](#it-stays-out-of-the-old-poss-way).
5. Pull the serial cable. The relay says `hub SILENT` and stops reading. Put it back: it carries on.

## How it was tried

In DOSBox, with its COM1 joined to the hub's end over DOSBox's null modem, on the real file of 23 April 2026:

| What | Result |
| --- | --- |
| The first sweep of the day, 114 orders | 20 s, and the mirror read order for order as the file itself |
| A new order added to the file | at the hub 0.7 s later, in one frame |
| A dish added to an open order | at the hub 1.8 s later |
| A frame damaged on the cable | refused by its checksum, sent again |
| The hub's end restarted with nothing | everything sent again, by itself |
| An order changed with the file's size and time left as they were | found by the slow sweep, counted as `late` |
| 15 quiet seconds | no order sent, 196 bytes of hellos |
| Before 6 in the morning, with yesterday's file and none for today | yesterday's file is read |

An emulator is not NetWare Lite: how the old POS and the relay share the file was not tried there.
