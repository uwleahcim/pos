# RELAY.EXE: the old POS's orders, down a serial cable

A DOS program for one PC on the old POS's network. It reads the day's order file off the shared folder and
sends every order that is new or changed out of a COM port to the hub, where `python -m pos.oldpos.cable`
listens (`backend/src/pos/oldpos/cable.py`). What the hub does with the orders is in
[docs/old-pos-orders.md](../../../docs/old-pos-orders.md).

`RELAY.EXE` here is built from `relay.c` with `build.sh` (Open Watcom 2, 8086 code: it runs on any PC that
runs DOS 5). It is 15 KB, loads no driver and hooks no interrupt.

## It stays out of the old POS's way

The old POS does not survive being refused its own file. A `COPY` of the file does exactly that: it opens the
file for itself alone and holds it for the whole copy. The relay is written around never doing so:

- **It never writes.** The file is opened read-only.
- **It opens the file shared** (`deny none`), as one more terminal would, not as `COPY` does.
- **It holds the file for milliseconds.** One opening reads two orders (about 5 KB) and closes. The whole
  file is never read in one go.
- **It mostly does not open the file at all.** A few times a second it looks at the folder's listing for the
  file's size and time, which opens nothing. It reads the open orders after the POS has written, again every
  10 seconds, and every order once a minute.
- **It gives way.** If the file cannot be opened, it waits a second. The count of those times is on its
  screen (`busy`) and in the hub's status.
- **It does not read while the hub is silent.** With the cable pulled it only says hello every 2 seconds.

None of this has run beside the real POS yet. **The first run is after closing**, with two terminals
ringing orders hard while it runs, before it is trusted with a service.

## Setting up

1. **The PC.** A spare PC that logs into the old network like a terminal is best. It does not run the POS.
2. **The cable.** A null-modem cable from its COM port to a USB serial adapter on the hub. Three wires are
   enough (TX, RX, ground); no flow control is used.
3. **On the DOS PC**, after the network is up and the POS's drive is there (say `F:`):

   ```
   RELAY F:\POS
   ```

   The folder is the one that holds the day's files (`042326`). The defaults are COM1 at 38,400 baud.
   `RELAY F:\POS COM=2 BAUD=115200` picks another port and speed. Esc stops it. Put the line at the end
   of that PC's `AUTOEXEC.BAT` so that it starts by itself.
4. **On the hub**: `python -m pos.oldpos.cable /dev/ttyUSB0 --baud 38400` (the same speed).

The relay's one line on the screen says how things stand:

```
042326  orders 114 to send 0 sent 231 hub ok busy 0 errors 0
```

`hub SILENT` means nothing answers on the cable. `busy` counts the times the file could not be opened.

| Setting | Default | What it is |
| --- | --- | --- |
| `COM=` | 1 | The COM port, 1 to 4 |
| `BAUD=` | 38400 | 300 to 115200. A usual order takes 0.2 s at 38,400 |
| `PER=` | 2 | Orders read each time the file is opened, 1 to 8. Fewer is gentler and slower |
| `GAP=` | 4 | Clock ticks (1/18 s) between looks at the folder |
| `FILE=` | today's date | Another file than today's, for a trial |

The file is found by the PC's own date, so its clock has to be right.

## How it was tried

In DOSBox, with its COM1 joined to the hub's end over DOSBox's null modem, on the real file of 23 April 2026:

| What | Result |
| --- | --- |
| The first sweep of the day, 114 orders | 20 s, and the mirror read order for order as the file itself |
| A new order added to the file | at the hub 0.7 s later, in one frame |
| A dish added to an open order | at the hub 2.7 s later |
| A frame damaged on the cable | refused by its checksum, sent again |
| The hub's end restarted with nothing | everything sent again, by itself |
| 15 quiet seconds | no order sent, 182 bytes of hellos |

An emulator is not NetWare Lite: how the old POS and the relay share the file was not tried there.
