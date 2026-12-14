# Orders from the old DOS POS

The restaurant's old POS runs on DOS 5.0 terminals that share one database file over NetWare Lite 1.1. The
plan is that those terminals stay the place orders are rung in for now. The hub reads the shared file and
puts every order on this POS as a check of its own, and **this POS prints every ticket**. The old POS stops
printing.

**Status, 11 December 2026.** Everything on the hub's side is written and tested: the cable from the old
network to the hub ([The cable](#the-cable)), reading the old POS's order file
(`backend/src/pos/oldpos/reader.py`), turning each order into a check here (`backend/src/pos/oldpos/place.py`),
and the watcher that stores what changed so that the screens show it and the tickets print
([The watcher](#the-watcher); tests in `backend/tests/oldpos/`). A whole real day, 23 April 2026, was run
through all of it: see [A real day](#a-real-day). How the old POS itself opens the file was read out of its
programs, and the cable is built to that: see
[How the old POS uses its file](#how-the-old-pos-uses-its-file). None of it has run beside the real POS yet.
See [What is not built](#what-is-not-built).

**13 December 2026: on the same computer.** The old POS no longer runs on its DOS terminals. Its six stations run
as DOSBox-X on one Ubuntu box, all on one shared folder (`pos-cdrive`), and print through their own print bridge.
A hub on that box reads the day's file straight from the folder: no relay PC and no cable. See
[On the same computer](#on-the-same-computer). What follows the cable's sections still holds for everything
after the mirror.

## On the same computer

`hubctl oldpos on /home/pos/pos-multi/pos-cdrive/WELLGIN` (a folder in place of a serial port) starts
`oldpos-folder` (`backend/src/pos/oldpos/folder.py`) in place of the cable's end. It keeps the same mirror and
status, so the watcher and the API take the orders exactly as they take the cable's.

- **Read-only, three ways.** The folder is mounted read-only into a container that has nothing else of the old
  POS and no network. The file is opened read-only and closed again at once. It takes no lock.
- **It never holds a station up.** The stations' record locks and sharing modes (`share=true`) are the host's
  advisory locks. A reader that takes none neither waits for them nor holds them, so a station saving an order
  never waits for it, which a copy over NetWare Lite did.
- **A record caught while a station writes it waits.** The file is read twice, one read after the other, and a
  record goes into the mirror only when both reads agree. One that differs is read again a second later. Of
  the reader's own check the number still has to be the record's place. The subtotal is not asked: the old
  POS saves the dishes of an open order before it writes their subtotal.
- **Light.** Once a second the file is asked its size and time; it is read (2 MB at most, from memory) only when
  they changed, and every 30 seconds in case. The folder's listing is read every 10 seconds for a new day's file.
  The container may use a quarter of one core: the box also runs six stations.
- **The day's file** is the newest one named by a date, as the stations name it, and none dated more than a day
  ahead of the clock.
- **The old POS's `MENU.DAT`** is copied from the folder whenever it changes: `hubctl oldpos menu` is not needed.
- **Nothing prints here** (`POS_OLDPOS_PRINT=off`, which `hubctl oldpos on <folder>` writes). The stations print
  every ticket through their print bridge, as they did before the hub read them. The orders go on as checks
  and the screens hear of them within two seconds. `hubctl oldpos print on` would print them here as well.
- **The customers' remarks** are looked up in the old POS's customer file (`CUSTOMER.DAT`), read like the
  day's file: read-only, no lock, 1 MB at a time, and only when its size or time changed or an order brought
  a new phone number. Only the remark lines of the phone numbers on the day's orders are taken, into
  `remarks.json` beside the mirror. No name, no address and no other customer's number is copied.
- **Nothing of the stations' other files is opened**: not `UTIL` (where a stray file can print), not the held
  orders' `B<n>`.

`hubctl oldpos status` says when the folder was last read, the day's file and its orders, and how many reads
caught a station in the middle of a write. `hubctl oldpos off` stops the reader.

## The old file is never written

The hub only ever reads a **mirror** of the shared file, which the cable brings it. The old POS's own file is
not opened for writing, locked or changed in any way, and no other file of the old POS is opened at all. If
the bridge stops, the old POS goes on as it does today. Only its tickets stop, because they come from this
POS. See [When the bridge stops](#when-the-bridge-stops).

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
  (`old_pos`), because the old POS's numbers start again. A to-go order's number here (`order_no`, on the
  ticket and the list) **is the old POS's number**: see [The numbers](#the-numbers).
- **Where it shows that a check is from the old POS.** The check carries `old_pos` among its fields (the
  number and the day above), which only the hub writes: every answer that gives a check's fields gives it,
  and the floor's answer says `old_pos: true` on such a check. On the screens its table on the floor map
  wears the tag **DOS** and names the old POS's server (`floor-map.md`), and its row in the list of checks
  is marked **DOS** in front of what the row says.
- **A delivery** (the old POS's `DELIVER`) is a to-go check that is brought (`handover: delivery`), with the
  street the cashier typed and the town as its address. `CARRY OUT` and `WALK IN` are to-go checks alike. The
  town alone is no address: the old POS writes its own town on every order.
- **An arrival time** (`Arrival 17:30` on the old POS's order form of a to-go order) is the time the order
  is for here: it is an order for later (`for_later`, `promised_at` at that time of the file's day), so the
  list of checks says `for 5:30 PM`, and the orders ahead and the prep list have it. It follows the old
  POS: another time there is another time here, and a time taken away there makes it an order for now. No
  text goes to the customer for any of it: nothing the old POS's orders do here sends one. Where this hub
  prints the old POS's orders itself (`hubctl oldpos print on`), the ticket of such an order waits for its
  time like any order sent ahead (`docs/printing.md`). A table's order has no such time.
- **The message** the cashier types about the whole order (`NUT ALLERGY`, `5:30`; 18 characters) is the
  check's note, and stays what the old POS says: changed there it changes here, taken away there it is
  taken away here. (The note was the address before, which was wrong.)
- **The two remark lines** on the old POS's order form (`NUT ALLERGY`, `GLUTEN FREE`, `SIDE DOOR`) are not
  in the order's record: they are the customer's, kept in the old POS's customer file by phone number. Where
  the hub reads the old POS's folder ([On the same computer](#on-the-same-computer)) they stand in the
  check's note after the message (`5:30 · NUT ALLERGY · SIDE DOOR`) and follow the customer file: a remark
  typed or taken away there for a customer whose order is here changes the note within ten seconds. The cable
  brings the day's file alone, so over the cable there are none.
- **A dish rung later** is added and sent by itself, as a second ticket.
- **A dish voided on the old POS, or gone from its order,** is voided here, and the void ticket prints if the
  kitchen had it.
- **A changed table, guest count or name** is set. **A voided order** is voided.
- **The same file read again** changes nothing.

**The dishes are found by their codes.** The menu here already uses the old POS's numbers as its dish codes
(C13, 801, K21), so nothing is matched by name (docs/original-pos.md). The modifiers are found by the kitchen
label the old POS printed: `XXXhot`, `NO MSG`, `NO BROCOL` (broccoli with the one-tap NO). So the ticket here
reads as the old POS's did, under the Chinese name. A modifier the dish does not offer is on the dish all
the same, as the old POS printed it, on a line of its own after the dish's choices: on the check, on the
screens and on the ticket. (They were one line in the dish's note before, which read as one modifier.) A
dish the menu does not have goes on **as written**, under the old POS's name. Nothing is left off.

**The price is the old POS's.** The guest is charged there, so each dish carries the price the old POS rang.
The menu's own price is kept beside it when the two differ.

## The order file

The old POS is a program of its own (Microsoft C, 1990), and its files are its own format, not dBase or
Btrieve. A day's orders are one file named by the date, `042326` for 23 April 2026, in fixed records of 2,384
bytes: record `n` is order number `n`, a 512-byte head (kind, totals, payments, name, phone, server, table)
and 52 dishes of 36 bytes (price, how many, the dish's code, two modifiers, sent, earlier round, printers). Mike
worked the layout out from the bytes against the old POS's screens; the offsets the hub reads are at the
top of `reader.py`. The names of the modifiers, and of dishes the menu here does not have, come from the old
POS's `MENU.DAT` (records of 200 bytes: code, name).

Four things the reader goes by:

- **Every dish on the old POS's ticket is on the check.** A dish the old POS has sent is a sent dish here. A
  dish saved and not sent yet (an order saved with F4, one held for a later time) is on the check as a dish
  that was not sent, and is sent here when the old POS sends it.
- **A deleted dish is a blanked row.** The old POS takes the row's code, price and modifiers away and leaves
  the row where it is. Byte 32 of a dish is **not** "deleted": it is 8 on every dish that went to the kitchen
  in an earlier round than the order's last, and the old POS shows and charges those (3,936 of them in the
  backup's 355 days). Read as deleted, they were missing from the checks here.
- **A dish's place in the record is its identity.** A deleted dish keeps its place, so the third dish of an
  order stays the third. A row that comes to hold another dish (the first was deleted and another rung in its
  place) is the first dish voided and the other added: a check's line never changes what it is.
- **A record caught half written is left out.** The copy is made while terminals write. A record whose
  number is not its place waits for the next copy, and so does one whose dishes do not add up to its
  subtotal when the file came down the cable. (The folder's reader knows a record is whole by reading it
  twice.)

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

On a hub the cable's end is a service of its own (`oldpos` in `infra/hub/docker-compose.yml`), started by
`hubctl oldpos on`. It is on no network: the serial port and the mirror's folder are all it has. A USB serial
adapter that is pulled and put back is opened again by itself when it comes back as the port it was. If
`hubctl oldpos status` still says the relay is silent, `hubctl oldpos on` again opens it anew.

## The watcher

The API looks at the mirror every second (`backend/src/pos/oldpos/watch.py`, `backend/src/pos/api/oldpos.py`).
A look that finds nothing new asks two files their size and time, and reads nothing.

- **Only what changed is read again.** The watcher keeps a checksum of each record as it last took it. A
  record that differs is read, run through `ops_for` against the check the hub holds, and what comes of it is
  stored like a screen's operations: the screens hear of it and the tickets print (`pos.api.owed`, as for
  online orders).
- **A hub that starts again takes nothing twice.** It reads the whole mirror once, and `ops_for` finds every
  check as it left it. Tried on the real day: the second pass and the pass after a restart changed nothing.
- **A bridge that is switched on prints nothing old.** At `hubctl oldpos on` the day's file may hold a whole
  day of orders, which the kitchen had from the old POS's own printers. So the watcher first waits until the
  relay has sent the whole file as it stands (some twenty seconds for a full day). The orders the file holds
  at that moment become checks **without tickets**. Everything rung after that moment prints, and so does a
  dish added later to one of those orders, and the void of one of their dishes. An order that is changed in
  the very seconds of the switching on goes with the quiet ones. `hubctl oldpos off` forgets where the day
  stood, so the next `on` begins the same way.
- **Everything else prints**, also late. A new day's file is no beginning: if the relay PC is switched on
  after the day's first orders, they print when it comes up. After the relay or the hub was away for a while,
  what was rung in between prints when it is back, the oldest first. That is right when the old POS's own
  printing is off, because the kitchen has not had those orders. If the old POS's printing was put back on
  meanwhile, `hubctl oldpos off` and `on` again takes the day as it stands without printing it.
- **One order that cannot go on does not hold up the others.** It is said in the hub's log once and tried
  again at every look.
- **A record caught half written waits.** The reader leaves it out, and it is taken at the look after the
  relay sends it whole.
- **A day's file that gets shorter stops the day.** The old POS never shortens its file, so that is `FH.EXE`
  having renumbered the orders ([above](#how-the-old-pos-uses-its-file)), or a file put back from a copy.
  The watcher takes nothing more of that day and says so in `hubctl oldpos status`. The next day starts by
  itself. `hubctl oldpos resume` takes the stopped day up as the file now is: every check whose number moved
  is changed to what that number now holds, and the kitchen gets the voids and the tickets for it. It is for
  a file that got shorter for a reason that left the numbers alone.
- **The old POS's `MENU.DAT` has to be on the hub** (`hubctl oldpos menu`): the names of its modifiers, and of
  dishes the menu here does not have, come from it. Without it nothing is taken. The relay never opens that
  file on the network. It is copied to the hub by hand, once, and again when the old POS's menu changes.
- **A standby hub takes nothing.** Its database takes no writes. The cable is on one hub: when another hub
  takes over, the cable is moved to it and `hubctl oldpos on` is typed there.
- **The bridge sends no text to a customer.** A to-go order carries the name and the phone number the old
  POS has. If somebody marks it ready on a screen here, the customer is texted as for any to-go order.

### The numbers

A to-go order from the old POS keeps **the old POS's number** here: that is the number on the old terminal's
screen, where the order is found again and paid. The old POS gives 1 to 900 in a day
([above](#how-the-old-pos-uses-its-file)). So a hub that takes the old POS's orders numbers **its own** to-go
orders (an online order, one rung on a screen here) **from 901**, and no number is out twice in a day
(`pos.orders.numbers`, `after`). A hub without the bridge counts from 1 as before.

### On the hub

| Typed on the hub | What it does |
| --- | --- |
| `sudo hubctl oldpos on <serial port> [baud]` | Names the port the cable is on and starts listening. The port is best named by its `/dev/serial/by-id/...` name, which stays the same; a port on the hub's own board (`/dev/ttyS0`) cannot be pulled out. The speed is the relay's `BAUD` (38400 unless said). What the day's file already holds goes on without tickets. Typed again while it is on, it opens the port anew and nothing else changes. |
| `sudo hubctl oldpos menu <MENU.DAT>` | Gives the hub the old POS's menu file |
| `sudo hubctl oldpos status` | When the relay was last heard, the day's file and how many orders it has, how many of them went on without tickets when the bridge began, how often the relay found the file busy (`busy`) and how many changes only a slow sweep found (`late`), and whether a day is stopped |
| `sudo hubctl oldpos resume` | Takes a stopped day up again |
| `sudo hubctl oldpos off` | Stops listening. The API looks at nothing. The mirror stays, and where the day stood is forgotten. |

The settings these write are in `docs/hub-settings.md` ("The old DOS POS"). The mirror is in a volume of its
own (`pos-oldpos`) and is in no backup: the old POS has the file.

## What is not built

1. **A trial beside the real POS.** The cable's two ends are written and were tried against each other in
   an emulator ([The cable](#the-cable)). They have not run beside the old POS. The first run is after
   closing, and it includes switching the relay PC off while orders are rung: the steps are in the relay's
   README.
2. **Turning off the old POS's printing**: it is pointed at a port with nothing on it (`NUL`, or an unused
   LPT). Whether the old POS still marks a dish sent when its printer is gone has to be tried on site.
3. **The dishes that go on as written** (above): a table from the old POS's code to the dish here.
4. **Saying on the screens that the relay is silent.** `hubctl oldpos status` says it. No screen does yet.

## Changed and paid on the old POS only

Mike decided on 13 December 2026: an order from the old POS is the old POS's. The screens here show it and
change nothing of it, and it closes here when the old POS has it paid.

- **View only.** A screen's operation on such a check is refused (`invalid_operation`, "This order is the old
  DOS POS's: change it and take its payment there"): no dish, void, discount, payment or move. The kitchen
  screens' own word that a dish is made (`done`) and the to-go stage alone (the pickup board's Ready) go
  through, because they change no dish and no money (`backend/src/pos/oldpos/gate.py`).
- **Paid there, closed here.** When the old POS marks the order paid, whatever the check here still owes is
  paid "elsewhere" with the note "Paid on the old POS", and the check closes. So the reports here count the
  sale, under Paid elsewhere. The amount is this POS's own reckoning of the check (the old POS's prices, this
  POS's tax), not the old POS's total.
- **Changed after it was paid**, or opened again on the old POS: the check is opened again here, changed, and
  paid and closed again (a second payment for what was added) when the old POS says paid.

## When the bridge stops

The old POS goes on taking orders whatever happens on this side: nothing is ever asked of it. What stops is
the tickets. `sudo hubctl oldpos status` says whether the relay is heard (it is silent after a minute without
a word from it), and the relay PC's own screen says `hub SILENT` when the hub does not answer. When the
bridge comes back, every order rung in between arrives and prints, the oldest first. The way back without
the bridge is to point the old POS's printing at its printers again. That is the reason to keep its printer
settings written down before they are changed. After that, `sudo hubctl oldpos off` keeps the hub from
printing the same orders a second time when the relay is heard again.
