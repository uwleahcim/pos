# Keeping a hub

How a hub's database is backed up and put back, how a hub is updated and how it goes back from an update, what
starts it again when it stops, what it keeps through a restart, where the event photos are, who reaches it, what holds its services in, and how
the versions it is built from are moved. Installing one is
`infra/hub/README.md`; what the hub does when something beside it fails is `docs/hub-reliability.md`.

Every command here is typed on the hub (or over SSH to it). `hubctl` asks for sudo itself.

| | |
| --- | --- |
| `hubctl backup` | A backup now |
| `hubctl backup list` | The backups there are |
| `hubctl backup nightly on` / `off` / `status` | One every night |
| `hubctl backup try` / `hubctl backup try <file>` | Whether the newest one (or that one) can be put back: tried out beside the database in use |
| `hubctl restore latest` / `hubctl restore <file>` | The database put back to a backup |
| `hubctl restore undo` | What the hub had before that restore, put back |
| `hubctl update` | The newest version, with a backup first and a way back |
| `hubctl rollback` | The version from before the last update |
| `hubctl status` | How the hub stands, and why it does not answer when it does not |
| `hubctl watch` / `hubctl watch on` / `off` | What the watch did last / whether it looks after the hub |
| `hubctl restart` / `hubctl restart <service>` | What does not run is started, a setting changed in `/opt/pos/.env` is taken, and the API (or that service) starts again |
| `hubctl firewall status` / `on <networks>` / `off` | Which networks reach the hub's API |

## A hub from before this guide

A hub installed before 2026-12 is updated by the `hubctl` it has, which knows nothing of what is written
here: it makes no backup first, does not wait for the API, and keeps no version to go back to. So the one
update that brings this takes a little more typing, once:

```
sudo docker tag pos-backend:local pos-backend:previous
git -C /opt/pos/src rev-parse HEAD | sudo tee /opt/pos/previous-commit
sudo hubctl update
sudo hubctl update
sudo hubctl status
```

The first two lines keep the version that runs now, so that `sudo hubctl rollback` can go back to it. The first
`update` is run by the old program and brings the new one. The second is run by the new one: it backs the
database up, gives the folders of `/opt/pos` that hold keys to the API's own user alone, finds nothing new to
build and says that the API is up.

Two things stay as they were until somebody turns them on, because the hub cannot know the answers itself:

- **A backup every night:** `sudo hubctl backup nightly on`.
- **Which networks reach the API:** `sudo hubctl firewall status` first, then `sudo hubctl firewall on` with the
  networks the screens are on ("Who reaches the hub" below).

## Backups

`hubctl backup` writes the whole database into `/var/backups/pos` as one file, `pos-<day>-<time>.sql.gz`, and
prints its name.

- **Root's alone.** The folder is `0700` and each file `0600`: a backup holds every order and every customer.
  A folder or a file that an earlier `hubctl` left open to the hub's other users is closed at the next backup.
- **Whole or not there.** A backup is written beside its name (`.tmp`) and takes the name only once the database
  came out whole and the file unpacks. A dump that fails half way leaves no file that looks like a backup, and
  `hubctl backup` says so and fails.
- **Kept two weeks.** A backup goes when it is more than 14 days old and is not among the 14 newest, so a hub
  that was off for a month still has its last fourteen. `POS_BACKUPS_KEEP=30` in `/opt/pos/.env` keeps more.
- **Every night**, once `hubctl backup nightly on` was typed: at about 3:40, or when the hub is next on if it
  was off then (a systemd timer, `pos-backup.timer`). `hubctl status` says when the newest one was made and
  whether one is made by itself; `hubctl backup nightly status` says when a night's backup failed, and
  `journalctl -u pos-backup` why. A new hub has it on from `bootstrap.sh`.
  A backup the hub missed while it was off starts as soon as the machine is on, which is before the database
  is: the night's backup waits up to three minutes for it (`POS_DB_WAIT` in the unit). `hubctl backup` typed
  at the terminal does not wait: a database that is down is said at once.

### Whether a backup can be put back

A file that is whole can still be one that does not load, and that shows on the day it is needed. So once a
week the night's backup is **tried out** (`POS_BACKUP_TRY_DAYS=7` in the unit): it is loaded, the way
`hubctl restore` loads one, into a database of its own beside the hub's (`pos_try`), the steps of orders in it
are counted, and that database is taken away again. The hub works on meanwhile, and its own database is only
read. `hubctl backup try` does the same at once, with the newest backup or with the one named.

- `hubctl status` and `hubctl backup nightly status` say which backup was tried out last, when, and whether it
  could be read back. (It is one line in `/var/backups/pos/tried`.)
- One that could not be read back makes the night's unit fail, is written down by the watch every day, and
  the next night's backup is tried again.
- It takes as much room as the hub's own database while it is looked at. A disk with less than twice that free
  is not filled for it: that night says so, and the next one tries.

### A copy somewhere else

The backups are on the hub's own disk. A disk that dies, a fire or a stolen mini PC takes them with the
database, so a copy belongs on another machine, and it leaves the hub encrypted: the backup is the customer
list. Nothing here is set up by `hubctl`; this is one way that works with what Ubuntu has (`age`, `rsync`).

1. **Once, on the machine that will hold the copies** (a Mac in the office, say), make the key that opens
   them. The key never goes to the hub; the hub gets only the line that locks.

   ```
   age-keygen -o ~/pos-backup-key.txt
   ```

   It prints `Public key: age1...`. Keep `pos-backup-key.txt` where a fire at the restaurant does not reach
   it (a password manager): without it no copy can be opened.

2. **On the hub**, `sudo apt install age`, then a script that locks each backup that has no locked copy yet
   and sends the locked ones away. Saved as `/usr/local/sbin/pos-backup-copy`, with the public key and the
   other machine's name in it:

   ```
   #!/bin/sh
   set -eu
   key=age1...                              # the public key from step 1
   to=mike@office-mac.local:pos-backups/    # where the copies go (over SSH, with a key of root's)
   out=/var/backups/pos-locked
   umask 077
   mkdir -p "$out"
   for file in /var/backups/pos/pos-*.sql.gz; do
     [ -e "$out/$(basename "$file").age" ] || age -r "$key" -o "$out/$(basename "$file").age" "$file"
   done
   find "$out" -name '*.age' -mtime +30 -delete
   rsync -a "$out/" "$to"
   ```

   `sudo chmod 700 /usr/local/sbin/pos-backup-copy`, try it once by hand, then let it follow the night's
   backup: `sudo crontab -e` and the line `30 4 * * * /usr/local/sbin/pos-backup-copy`.

3. **Opening one**, on the machine that has the key:
   `age -d -i ~/pos-backup-key.txt pos-20261201-034012.sql.gz.age > pos-20261201-034012.sql.gz`. Put on a hub
   in `/var/backups/pos`, `hubctl restore` takes it.

### What a backup does not hold

A new mini PC needs more than the database to become the hub that was lost. These are small, change seldom,
and are kept the same way (locked with the same public key, away from the hub):

| What | Where on the hub | Without it |
| --- | --- | --- |
| The hub's file of secrets: the database's password, `POS_SECRET` if set, every key `hubctl` was told | `/opt/pos/.env` | Each key is typed again |
| The secret that opens the keys typed in the app and the staff's face templates, where `POS_SECRET` is not set | `/var/lib/docker/volumes/pos_pos-keys/_data/vault.key` | Those keys are typed again and the faces enrolled again: the database holds them sealed |
| Apple's push key | `/opt/pos/apns/*.p8` | Downloaded once from Apple and never again: a new key is made there |
| The hub's keys for the PBX | `/opt/pos/pbx/`, `/opt/pos/pbx-recordings/` | `hubctl pbx link` and `hubctl pbx recordings link` make and place new ones |
| The event photos' pictures ("Event photos" below). What is known of each photo is in the database, so in the backup | `/opt/pos/photos/` | Every step of a check keeps its name and its time; where its picture would be, the history shows a crossed-out camera |

One locked file of the first four, to copy away after any of them changes:

```
sudo tar -cz -C / opt/pos/.env opt/pos/apns opt/pos/pbx opt/pos/pbx-recordings \
  var/lib/docker/volumes/pos_pos-keys/_data/vault.key | age -r age1... -o pos-hub-keys.tgz.age
```

(A hub with `POS_SECRET` in its file may have no `vault.key`: leave that path out there.)

The pictures are no key and are not small (up to some 3 GB), and they are pictures of the staff: a copy of
them leaves the hub locked like a backup does, as often as the pictures are worth to you.

```
sudo tar -c -C /opt/pos photos | age -r age1... -o pos-photos-$(date +%Y%m%d).tar.age
```

Put back on a hub with `age -d -i ~/pos-backup-key.txt pos-photos-20261201.tar.age | sudo tar -x -C /opt/pos`,
then `sudo chown -R 10001:10001 /opt/pos/photos`, so that every picture is the API's own to read.

## Putting a backup back

```
sudo hubctl backup list
sudo hubctl restore latest          # or: sudo hubctl restore pos-20261201-034012.sql.gz
```

**Everything written since that backup is gone from the POS**: orders, payments, changes to the menu. It asks
before it does anything, and only a typed `y` is a yes (`--yes` does not ask).

What it does, and what it leaves when a step fails:

1. Checks that the file is a whole backup. One that is not changes nothing.
2. Backs up what the hub has now.
3. Loads the backup into a database beside the one in use. The POS goes on working meanwhile. A backup that
   does not load changes nothing.
4. Stops the API for a moment, exchanges the two databases, and starts it again. What the hub had is kept
   beside it (as the database `pos_before_restore`) until the next restore.
5. Waits for the API. If it does not come up on the backup, the database the hub had is put back. Should
   that fail too, it says so: the hub's database is then the backup, what it had is still the database
   `pos_before_restore`, and `hubctl restore undo` puts it back.

Before the two databases change names, whoever else is connected to them is told to go and given five seconds
to be gone.

`sudo hubctl restore undo` puts back what the hub had before the last restore.

Three things that are in the database since December 2026 ("What a restart keeps" below) come back as they
stood at the backup, like everything else:

- **The papers that waited for a printer when the backup was made wait again**, and print as soon as their
  printer answers, also the ones that have printed since: the database no longer knows that they did. A
  backup made at night, when nothing waits, brings none. Papers asked for after the backup are gone with
  it; what is on paper is on paper.
- **The day's order numbers go on from the orders the backup holds.** An order taken after the backup is gone
  from the POS, and its number is given again: a bag in the kitchen may carry the number of an order the
  POS no longer has.
- **The photos the backup knows keep their pictures**, which are files and were not touched. The pictures
  taken after the backup stay on the disk too, with no step to show them at: `hubctl restore undo` finds
  them where they were, and without an undo they go when they have had their thirty days, like every other.

## Updating

```
sudo hubctl update
```

1. **A backup first.** No backup, no update (`hubctl update --no-backup` for a hub whose database is down on
   purpose).
2. **The new source**, fetched as the user who owns the clone in `/opt/pos/src`, with that user's own access to
   GitHub. Before, root fetched it: with root's keys or none, leaving files in the clone that its owner could
   no longer write. (Where only root has a key for GitHub, it fetches as root as before, and says so.)
3. **The `hubctl` that came with the source does the rest**, so what a version needs done at an update is done
   by the update that brings it.
4. **The image is built**, and the one that ran is kept as `pos-backend:previous` (by a name it is given
   before the build, see below), with the commit it was built from in `/opt/pos/previous-commit`. A build that fails changes nothing: the hub runs on as it was.
   An update that brings only new scripts or new settings for the services (`hubctl`, `docker-compose.yml`)
   builds the image the hub already has, and is an update like any other: the version that ran is kept, and
   it is undone when the API does not come up.
5. **The services start on it, and the update waits for the API** (two minutes at most). As it starts, the
   hub brings its database up to what the new version needs (`migrations.md`: a new table or column is a
   numbered step, applied once and written down; `hubctl status` says which the database has). When the API
   is up, the update says so. When it is not (a step that failed leaves nothing of itself in the database
   and keeps the hub from starting), the hub **goes back by itself** to the version before, prints the new
   one's last words, and the update fails. The version that did not start is not kept: `hubctl rollback`
   afterwards goes where it went before that update (or says there is nothing to go back to), never to the
   build that left the hub down.
6. **The firewall's rule is put in place again** where the owner named networks (`hubctl firewall`): an
   update may make the services' networks anew.

**An update that worked says so on its last lines:** `Updated (1a2b3c4 to 5d6e7f8), and the API is up.`, or
`Nothing new to build; the API is up.` Any other ending means the hub does not run the new version. An update
that ends where it does not mean to says `The update STOPPED before the new version was started`, under
whatever stopped it, and the hub runs on as it was. (That line is only said of the new version's own container:
where Docker stopped before it came to the API, the old one still answers, and the update says that instead.)

**It goes on when the window is closed.** From the build on, the update is a service of the machine's own (the
unit `pos-hubctl`), and the terminal only shows what it says; `hubctl rollback` and `hubctl restore` (once its
question is answered) run the same way. A laptop that is closed, Wi-Fi that drops or a Ctrl-C ends the window
and not the update. Before, it ended the update, and one that was just waiting for a version that did not start
never went back: the hub stayed down.

- `hubctl update` typed again while one is at work shows that one, and starts no second.
- `hubctl status` says what the hub is at, or how the last one ended (`ended well`, `ended with TROUBLE`,
  `was CUT SHORT` by a machine that was switched off). Everything it said is in `/opt/pos/hubctl.log`.
- Only one of them is at work at a time, and the watch (below) keeps its hands off meanwhile.

**What earlier updates left on the disk goes** once the new version is up: images that no name carries any more,
and what Docker kept to build them faster and has not used for two weeks. The version that runs and the one
before it stay. An update also brings less than it did: the image holds the face models and the packages
in layers of their own, so one that changes only the hub's code adds a few megabytes, not some hundreds.

It did not always. On a hub whose Docker keeps its images in containerd's store (a new install of Docker
does), every update built the new version and ended on `Error response from daemon: No such image`, before
starting it, and said nothing more: the hub ran the version of the day before with nobody the wiser (found
2026-12-01). Two things about that store, which `hubctl` now goes by:

- **An image is there for as long as a name carries it.** The build that takes `pos-backend:local` leaves
  the image that ran with no name, and the id read before the build then names nothing. So the version
  that ran is given a name of its own before the build (`pos-backend:before-update`) and kept from that
  name, never from its id; `hubctl rollback` swaps the two versions by names as well.
- **A build of nothing new is a new id every time** (a build is signed with the moment it was made). So
  whether an update brought another image is told by what the image is made of (its layers and what it is
  set to run with), and when it is the same, the image that runs takes its name back: an update that
  brought nothing starts nothing again, and leaves the version to go back to as it was.

The database is not touched by going back: nothing written is lost. What the new version added to it (a
table, a column) stays, and the version before runs on it: a migration only ever adds (`migrations.md`).

## Going back

```
sudo hubctl rollback
```

The hub runs the version from before the last update again: its image and the source it was built from, with
the `hubctl` of that version. The database stays as it is. A second `rollback` goes forward again to the
version it left, and `hubctl update` fetches and builds the newest.

Should the earlier version not work with what the newer one wrote to the database, the backup made before the
update is in `hubctl backup list`, and `hubctl restore` puts it back: with it goes everything since the update.

## The watch

Docker starts a service again when it ends by itself. It does not start one that never started, one that hangs, or
one that an interrupted command left stopped, and it tells nobody. So the machine looks after the hub: every
minute the timer `pos-watch.timer` asks the API whether it is there (`hubctl watch run`).

| The API | What the watch does |
| --- | --- |
| does not answer, for a minute or two | Nothing: that is a restart |
| does not answer for three minutes | Starts every service that should run and does not, with the versions the hub had, and again every five minutes after that. A service that runs is left alone |
| runs, for ten minutes and more, and says nothing | Starts it again. (One that has just started is given its time: it may be bringing its database up to date) |
| answers that it cannot work (its database is away) | Starts the database when it does not run; the API itself is left alone |
| answers | Nothing. Once a day at most it writes down that the disk is 85% full or more, that the newest backup is older than a day and a half on a hub that makes one every night, or that the last one tried out could not be read back |

**It writes down what it did**, with the time, in `/opt/pos/watch.log` (and in the machine's journal, `journalctl
-t pos-watch`): that the hub did not answer and what Docker said of the API, what it started, and when the hub
**The machine is on the restaurant's time** (`POS_TIMEZONE`). Ubuntu Server is installed on UTC, five hours ahead of
Boston in winter: there the hour at which a hub may restart for a security update, 4:30, is half past eleven in the
evening, the night's backup is made at twenty to eleven, and every time `hubctl` says is five hours off. Until December
2026 nothing changed that. `bootstrap.sh` and `hubctl update` now put a machine that is on UTC on the restaurant's
time, and say so. A machine on any other time was put there by somebody, and stays. The backups there are get the names
they would have had, so the newest is still the first of the list. `hubctl status` says what time the machine has.

answered again. `hubctl watch` shows the last of it, and `hubctl status` the last line. The API's own last words
from before anything was started are kept in `/opt/pos/last-words.log`. It tells nobody outside the hub.

It is on from the first update that brings it, and on a new hub from `bootstrap.sh`. **Stopping a service on
purpose** (the database, to work on it by hand) needs `sudo hubctl watch off` first, or it is started again three
minutes later; an update leaves it off, until `sudo hubctl watch on`. While an update, a way back or a restore is
at work the watch does nothing.

What it cannot do is start a machine that is off, or a virtual machine whose host is: `docs/hub-on-a-mac.md` is
what to set on that host, once.

### What a manager sees of it in the app

All of the above is on the hub, where nobody looks while the restaurant is open. So every minute the hub answers,
the watch also leaves a note of it for the hub's own program (`/opt/pos/machine/state.json`, a folder that
program may only read), and the app shows it to **a manager or an owner** who is signed in:

- **A red dot on the cloud** in the bar while something wants doing. It comes and goes on a button that is
  always there, so nothing in the bar moves. A number (what waits to be sent) and a "!" (what a hub did not
  add) are this screen's own to say and stand there before it.
- **A row for it on the card behind the cloud**, with what to type on the hub:

| The row | When |
| --- | --- |
| The hub has no backup / No backup since Fri Dec 25, 03:41 | The hub makes one every night, and the newest is older than a day and a half |
| The last backup tried could not be read back | "Whether a backup can be put back", above |
| The hub's disk is 91% full | From 85% |
| The hub was started again 4 times in a week | From three times. Once or twice it came back by itself, and that is what it is for |
| The computer the hub runs on was asleep | The first time, and until two days went by without ("The clock", below): it sleeps again tomorrow, and one setting ends that |

- **The last row, "The hub itself"**, says the rest, and nothing a row above it has said: when the last backup was
  made, how full the disk is, and when the hub was last started again within the week, for how many minutes it was
  away and why (it had stopped, it ran and did not answer, it could not reach its database, the whole machine
  was started again, after a power cut say, or the computer it runs on was asleep). A hub that makes no backup by
  itself says so there, without a dot.
- With the watch off the card says **"Nothing starts the hub again if it stops"** and nothing else, since nobody
  has looked. So does a hub whose watch has not written for a quarter of an hour.

Nobody else sees any of it, and the hub tells nobody else (`GET /hub/machine`). A screen asks as a manager signs
in, every five minutes after that, and when the card is opened. While no hub answers the card says that, and not
how the disk was. **It is seen only by a manager who looks at the app**: nothing is sent to a phone.

## The clock

Everything the hub writes down carries its time: the tickets, the time clock, and which day a sale counts for
(until four in the morning a sale is still the evening's). The screens go by it too. chrony keeps it, from several time
servers on the internet.

A mini PC's clock runs while the PC is on. **A virtual machine's stands still** while the computer it runs on
sleeps, or while the virtual machine is put aside and taken up again, and then goes on behind by as long as that
was. Nothing in Ubuntu mends that soon. On a virtual machine that was put to sleep for two minutes to see
(December 2026), chrony went on saying for six minutes that the clock was right to a millionth of a second. Then it
believed its servers and began to bend the clock, a second in twelve: 25 minutes for the two, days for a night.

So on a virtual machine the watch asks the time servers every minute. When most of those that answer say that the
clock is out by more than two seconds, it has chrony forget what it learned before, ask them anew, and set the clock
at once: the same virtual machine was right again a minute after it woke. The watch writes that down with
everything else it does (`hubctl watch`), and a manager is told in the app of a sleep of a minute or more, with the
setting that ends it.

- `hubctl status` asks the servers as well, on any machine. Its line `time:` ends in **OUT BY 120 SECONDS, say the
  time servers** where the clock is wrong all the same: the watch is off, or could not put it right.
- One server that is wrong itself is outvoted. Without internet nobody can say, and nothing is done until the line
  is back.
- What a Mac needs so that it never sleeps under a hub: `docs/hub-on-a-mac.md`.

## When the hub does not answer

`sudo hubctl status` says why, on the line `api:`: that it stopped and with which exit code, that it stops again
each time it starts, that it had run out of memory, that it was never started and what Docker says of it, or
that it runs and does not answer; and under that the last fifteen lines the API wrote. The lines below say
what was asked of the hub last and how that ended, whether the hub is watched and what the watch did last, and
how old the newest backup is. It is never kept waiting by an API that hangs.

`sudo hubctl logs api` shows what the API says as it says it, each line with the hub's own time in front (Docker
keeps the time; the lines themselves have none). What the hub notes of its own work is among them since December
2026: a key that was set or taken away and by whom, a call somebody listened to, a migration that was applied, the
PBX's link up. Before, only its warnings arrived there. No line names a customer or a number that called.

Then `sudo hubctl restart`: it starts what is missing and the API again, and leaves the database alone. (Until
December 2026 it started everything again, the database too, and did not start what was missing.) After an
update, `sudo hubctl rollback`.

## What a restart keeps

Three things the hub kept only in its memory until December 2026 are in its database now (migration 3,
`migrations.md`). They are there when the hub starts again (an update, a power cut, a restart for a security
update), and on a location's second hub when it takes over.

- **The papers that wait for a printer.** A ticket, a bill or a label that had not printed when the hub
  stopped prints when the hub is up again: it goes through what waits every few seconds. Before, such a
  paper was gone, and the print log said "Never printed: the hub restarted before it came out".
  A paper that was being handed to its printer in the very moment the hub died **prints once more**, about
  fifteen seconds after the hub last said it held it (so, as a rule, as soon as the hub is back): nobody
  knows whether it came out, and twice is better than not at all. Everything that only waited prints once.
  A hub that is **stopped** (an update, a restart) is no hub that died: it starts no paper any more, waits
  up to four seconds for the one a printer is taking, writes down that it printed, and only then stops. So
  an update in the middle of service brings no second copy, unless a printer takes longer than that over
  its paper.
  A paper a screen asks for a second time after a restart is still one paper, for the six hours (and the
  2,000 papers) the hub remembers what printed.
- **The day's order numbers.** The last number given on each day of service is written down as it is given
  (the table `order_number`), and the first number a hub gives on a day is also held against that day's
  orders. An update, a restart, a backup put back and a hub that takes over all count on from there, and
  two orders taken in the same moment are given two numbers. A number is taken in the same step of the
  database that stores its order, so none is left out for an order that was refused, sent twice or cut
  short by the power (`counter-mode.md`, "Order numbers"); none is given twice.
- **The event photos**: the next section.
- **A ticket that was still to be made** (since 7 December 2026, migration 8). The log had a fire and the
  hub stopped before the fire's ticket was made, or the call failed there: what is owed for a stored step
  is written down with it, and a hub that starts makes it up before anything else (`after-a-step.md`).
  Before, such a dish counted as sent and was never printed.

A paper waits for its printer for as long as that takes, and now through a restart too: an update no longer
empties the line of a printer that is off, and its papers come out when it is on again, whenever that is.
The papers of a printer that was taken away for good are tried every few seconds for good. The print log's
**Problems** shows what waits and for which printer; taking them away is one line in `sudo hubctl psql`, with
the printer's address in it:

```
DELETE FROM print_job WHERE status <> 'done' AND printer = '192.168.1.87';
```

**A location's second hub**, while it follows the first, has all three as the first wrote them. It hands no
paper to a printer and gives no order number itself: a screen that asks it for either is told to ask the hub
in charge (503 `read_only`), as it is for an order. From the moment it takes over, the papers that wait and
the day's count are its own. Until then a test print or a bill asked of the standby is not printed by it
(before, it printed from a line of its own that the other hub knew nothing of).

## Event photos

A screen takes a small picture of whoever stands at it with a step that matters (a send, a void, a comp, a
discount, a payment, a sign-in by face), and a manager sees it beside that step in a check's history
(`check-history.md`). Until December 2026 the hub kept the newest 2,000 in its memory, and lost them all
whenever it stopped.

- **What is known of a photo** (which step, who, when, from which screen) is a row in the database (the
  table `event_photo`): it is in every backup, and on the second hub.
- **The picture is a file on the hub's own disk**, in `/opt/pos/photos`, some 30 KB each, a few thousand on a
  busy day. The folder is the API's own user's and nobody else's (`0700`, user 10001), like the folders that
  hold keys; `bootstrap.sh` makes it on a new hub and `hubctl update` on a hub in use, before the services
  start. A picture is written beside its name first and takes the name only once it is whole, and the name
  is a fingerprint of the photo's id (`3f/3fa9...e1.jpg`), never anything a screen sent.
- **Kept thirty days, and 100,000 photos at the most**, the oldest going first, the row and its picture
  together, as new photos arrive. `POS_PHOTOS_DAYS=60` in `/opt/pos/.env` keeps them longer (ninety days at
  the most), `POS_PHOTOS_KEEP=20000` fewer of them (ten million at the most, also for `inf`; a number that
  makes no sense keeps the usual 100,000); `sudo hubctl update` then starts the API with it. Once a day the
  folder is gone through for pictures no row names (a hub that lost its power at the wrong moment, a backup
  that was put back): those go when they have had their days too, so nothing outlives them. Both are done
  beside the photo that set them off, never before the screen has its answer, and a folder among the 256
  that cannot be read is passed over and the rest gone through.
- **`hubctl status` has a line for it:**

  ```
  photos: 1842 kept in /opt/pos/photos (61M)
  ```

  `photos: /opt/pos/photos is not the API's own, so no photo is kept` means the folder was made by somebody
  else (Docker makes it as root's when it is missing as the services start): `sudo hubctl update` puts that
  right. Until then every step goes through as always, the hub's log says once as it starts that no photo
  is kept, and each screen holds on to its newest fifty pictures and offers them again (after five seconds,
  then less and less often, once a minute in the end), so they arrive once the folder is right. The hub
  answers such a photo with 409 `photos_unavailable`, which is no failure of the hub: the screens stay with
  it, and none goes to the second hub, to the cloud or into taking orders offline over a photo.
- **Not in `hubctl backup`**, which is the database: "What a backup does not hold" above says how to keep a
  copy, and "Putting a backup back" what a restore does with them.
- **With two hubs, each has the pictures it took.** The rows are on both, so after a failover the history
  lists every step with its time and its name, and shows a crossed-out camera where the picture is on the
  other hub's disk. Copying one hub's `/opt/pos/photos` into the other's (`rsync -a`, then
  `sudo chown -R 10001:10001 /opt/pos/photos` there) brings them together: the names never clash.

## Who reaches the hub

Three things decide it: the hub's firewall (ufw), a rule for the API's port that Docker heeds, and SSH.

**The API's ports, 8000 and 8443** (plain http and https, docs/tls.md: the same API, and the rule below holds
for both). Docker publishes a service's port by rules of its own, ahead of ufw's: the line
"port 8000 from the POS network" that `bootstrap.sh` gave ufw never applied to it, and the API answered
whoever could reach the hub. `hubctl firewall` puts the rule where Docker heeds it (its `DOCKER-USER` chain).
The owner names the networks, because the hub cannot know which ones the screens are on: the printers'
network and the screens' are not always the hub's own.

```
sudo hubctl firewall status
sudo hubctl firewall on 172.19.1.0/24,10.27.1.0/24
```

- `status` says who may reach the API now, and **which addresses did in the last day**. Read it before `on`.
- `on` is refused when an address that reached the API in the last day is in none of the networks named: a
  screen among them would lose the POS. Name its network too, or `--yes` if they are no screens.
- The rule is in place again after every restart of the hub or of Docker (`pos-firewall.service`), after
  every `hubctl update` and `hubctl rollback`, and when `bootstrap.sh` is run again on the hub (as the
  networks were named: a second run changes nothing about who reaches the API).
- `off` is as before: every address that can reach the hub reaches its API.

What the hub's own containers send each other (the door to the API) is let through by the interface it comes
in on: each network of Docker's by its name, as Docker gives them (`docker0`, `br-<the network's id>`).
Before, anything on an interface called `br-…` passed for one of them, so a hub whose own network is a bridge
of that name (`br-lan`) let everybody on it through. The names change when the services' networks are made
anew, which `hubctl` only does at an update; after a `docker compose down` by hand, `hubctl firewall status`
says that the rule is behind and `sudo hubctl firewall apply` puts it right. Until then the door cannot reach
the API (online orders wait); the screens are not affected.

The port is open on IPv4 only (`0.0.0.0:8000` in the compose file). The rule above is an IPv4 rule, so on
IPv6 nothing listens at all; a screen that finds the hub by a name which gives an IPv6 address falls back to
the IPv4 one.

A new hub gets `hubctl firewall on <its LAN>` from `bootstrap.sh`. A hub in use is left as it is until
somebody types it. A screen that says it cannot reach the hub right after `on` is on a network that was not
named: `sudo hubctl firewall off`, then `on` again with it.

**The screens find the hub by themselves.** The hub says on its network that it is a POS hub, and a device
being set up shows it in its Settings, so nobody copies the hub's address (`docs/finding-hubs.md`).
`avahi-daemon` says it, from a file `hubctl update` writes at every update; nothing is opened for it that
was not open (5353/udp, from the hub's own network). `hubctl status` has a line for it:

```
found: the screens find this hub by themselves on its network (shown in a screen's Settings)
```

`found: the screens do NOT find this hub by themselves` means avahi is not installed or not running:
`sudo apt-get install avahi-daemon`, `sudo systemctl enable --now avahi-daemon`, then `sudo hubctl update`.
A screen on another network than the hub's does not hear this. It finds the hub by its name instead, when
that network has a way to the hub, the firewall above lets it in, and the router knows where `pos-hub1` is
(`docs/finding-hubs.md`, "A hub on another network": one `ping` tells); otherwise the address is typed.

**The screens' own keys.** The firewall says which networks reach the API; the screens' keys say which
screens (`docs/screens.md`). A manager enrolls each iPad and Mac once, on the screen itself, and once the
location turns the rule on (Location, Screens, "Enrolled screens only") the API turns away a screen without
a key. From the terminal:

```
sudo hubctl screens                      # every screen enrolled, and the rule
sudo hubctl screens revoke <id or name>  # a lost iPad is turned away from its next call on
sudo hubctl screens rule on|off
```

`hubctl` sends a key of the terminal's own with its calls to the API (ten minutes, minted by the API's own
program), so its commands keep working with the rule on.

**The push door, 8090,** listens on the hub itself and is reached from outside only through the tunnel
(`docs/online-orders.md`). Never forward a port from the internet to 8000.

**ufw.** `bootstrap.sh` adds its rules and turns ufw on where it is off. Run again on a hub in use, it no
longer resets ufw: before, a second run threw away every rule its owner had added, and for the seconds
between the reset and the new rules the hub had none.

**SSH.** Where the hub's admin has a key in `~/.ssh/authorized_keys`, `bootstrap.sh` turns passwords off for
SSH and root's sign-in over SSH with them (`/etc/ssh/sshd_config.d/10-pos-hub.conf`). Where the admin has no
key yet it changes nothing and says so: put a key on the hub (`ssh-copy-id`) and run it again. A key is a
line of that file with a key in it that opens a shell: a file with only a note in it, half a pasted line, or
a key tied to one command (`command="…"`) does not count. `--keep-ssh-passwords` leaves passwords on, and
turns them back on where an earlier run had turned them off.

The networks given to `bootstrap.sh` (`--lan`, `--ssh-from`) are networks of your own: `0.0.0.0/0`, every
address there is, is turned away.

**Restarts for security updates.** A hub restarts by itself only for an update that needs it, at a quiet hour
that goes by its number: `pos-hub1` at 04:30, `pos-hub2` at 04:50, and so on, so the two hubs of a location
are never down together. That is the restaurant's time ("The clock" above). `--reboot-at 05:10` names another time, `--reboot-at never` none.

## The hub's containers

`infra/hub/docker-compose.yml`. Four services run all the time (the database, the API, the push door, the
tunnel's keeper), one when desk phones are linked (the tunnel to the PBX), and one when the cable from the
old DOS POS is on this hub (`oldpos`, `docs/old-pos-orders.md`): that one is on no network at all, and has
the serial port and the folder of its mirror and nothing else.

**Kept apart.** Three networks, so that what the internet can reach is not a neighbour of the database:

| Network | On it |
| --- | --- |
| `internal` | The database, the PBX's tunnel, the API |
| `door-api` | The push door and the API |
| `door` | The push door and the Cloudflare tunnel |

The tunnel reaches the door and nothing else. The door reaches the API and nothing else: not the database,
not the PBX's manager port. Before, all five were on one network.

**Held in.** Every service runs as a user of its own and not as root, with none of root's capabilities and no
way to gain one, and can write nowhere but its own volumes and a `/tmp` that is gone when it stops. Each has a
most of memory and of processes, far above what it uses, so that only a runaway meets it: 2 GB for the API
and for the database (`POS_API_MEMORY=4g`, `POS_DB_MEMORY=4g` in `/opt/pos/.env` set another).

**Logs that end.** Each service's log is five files of 20 MB, the oldest thrown away. Before, a log grew for
as long as the hub ran, on the disk the database is on. `bootstrap.sh` sets the same for every other container
on the hub (`/etc/docker/daemon.json`), leaving alone whatever that file's owner put there.

**The PBX's tunnel knows the PBX.** It reads the hub's key and the PBX's host key from `/opt/pos/pbx` and can
change neither, and opens no tunnel to a machine that shows another host key than the one on file. A PBX
that was installed anew shows a new key: `hubctl pbx status` says the tunnel is down, and
`sudo hubctl pbx link root@<pbx>` meets it again.

**The folders that hold keys** (`/opt/pos/apns`, `pbx`, `pbx-recordings`) **and the event photos' pictures**
(`/opt/pos/photos`) are the API's own user's and nobody else's (`0700`, user 10001). An update sees to it.

## What hubctl takes from you

- **A secret is kept as it was typed.** A value with a `$`, a quote, a `#` or a space in it is written to
  `/opt/pos/.env` so that Docker Compose reads back exactly that. Before, the PBX's secret `pa$word` reached the
  API as `pa`, and the phones did not link. A secret already in the file is kept as it is when Enter alone
  is pressed.
- **The PBX is named `user@host`** and nothing else, and the manager interface's user is a plain name: what is
  typed goes into an `ssh` command and into the hub's file.
- **A test push goes out as JSON** whatever the screen is called, and a key taken off the app is named to the
  database beside the statement, never pasted into it.
- **A sheet of customers goes to the API on its standard input** (`hubctl customers import`,
  `customer-list.md`), never onto a command line, and what comes back is how many, never who. The file
  you name is read where it lies and is not copied anywhere.
- **Whatever `hubctl` writes is root's alone** unless it says otherwise.

## Moving the pins

What a hub is built from is named by version and by checksum, so the image a hub builds today is the one
that was tested, and the one another hub builds next month. Nothing of it moves by itself. Each pin is moved
in a pull request, which CI tries on a real hub layout before it reaches a restaurant.

One thing is not named by version: Debian's own packages. The ones the base image came with (OpenSSL and the
C library among them) and the ones the image adds (a font, the ssh client, ffmpeg and poppler) are that
Debian release's own on the day their layer is built, its security fixes among them. A machine that has
built the layer keeps it, so a hub's are as old as that layer. `DEBIAN_NO_OLDER_THAN` in the Dockerfile is the
day to move: a later one makes every hub build the layer again at its next `hubctl update`.

**Of an image, the digest of the whole tag**, and not of one kind of processor: a hub may be a mini PC (x86-64) or a
virtual machine on a Mac (arm64), and each finds its own behind the one name. `docker buildx imagetools inspect
<image>:<tag>` says it on its line `Digest:`, with the kinds of processor it is for below. CI builds on both.

| What | Where it is named | Moving it |
| --- | --- | --- |
| The Python packages | `backend/requirements.lock` (the image) and `requirements-dev.lock` (the tests) | `backend/lock.sh --upgrade` writes both again from what PyPI has today; `backend/lock.sh` alone after a change to `pyproject.toml` |
| Python itself | `backend/Dockerfile`, `python:<version>-slim-...@sha256:...`, three times | The new tag and the digest Docker Hub shows for it, in all three lines |
| Debian's own packages | `backend/Dockerfile`, `DEBIAN_NO_OLDER_THAN` | Today's date. Nothing else: the layer is built again and takes what Debian has that day |
| PostgreSQL | `infra/hub/docker-compose.yml`, `postgres:16.<n>-alpine...@sha256:...` | A newer 16.x the same way. Version 17 is not a new pin: it needs the database moved |
| Cloudflare's tunnel program | `backend/Dockerfile`, `CLOUDFLARED_IMAGE` | Cloudflare keeps a version working for a year: at least that often. `POS_TUNNEL_IMAGE=cloudflare/cloudflared:<version>` in `/opt/pos/.env` moves one hub ahead of the pin |
| The face models | `backend/Dockerfile`, by their SHA-256 | They do not change |
| GitHub's actions | `.github/workflows/*.yml`, each by its commit with its release beside it | The commit GitHub shows for the newer release's tag, and the comment with it |
| The scanner of the image and of the app's packages | `.github/workflows/audit.yml`, `GRYPE_VERSION` and `GRYPE_SHA256` | The newer release's number, and the line for `grype_<version>_linux_amd64.tar.gz` in the `checksums.txt` of that release ([github.com/anchore/grype/releases](https://github.com/anchore/grype/releases)) |
| The app's packages (no part of a hub: the screens run them) | `apps/pos_app/pubspec.lock`, which `flutter pub get` writes from `apps/pos_app/pubspec.yaml` | `flutter pub upgrade <package>` in `apps/pos_app` for one package, `flutter pub upgrade` for all of them, each as far as `pubspec.yaml` allows |

**When the `audit` workflow is red.** It asks three things every Monday, and whenever a lock, the Dockerfile
or the workflow changes. Its three jobs are red for different reasons.

- **`packages`** asks the Python advisory database about both locks. Red: a package the hub runs on has a
  known flaw at the version locked. Its log names the package and the version that mends it.
  `backend/lock.sh --upgrade`, the tests, a pull request, and `hubctl update` on the hubs once it is merged.

  **Where no version mends it yet**, no pin can be moved, and the job stays red until somebody has read the
  flaw: what it is in, and whether the hub does that. If the hub runs safely with it, it goes in
  `.github/pip-audit.toml` with the package, the reason and the day
  (`backend/tests/hub/test_workflows.py` refuses one without). The job says it again at every run, and is
  red on the day a version mends it: then the lock moves and the finding comes out. If the hub does not
  run safely with it, what changes is the part of the hub that leans on the package. The first was a flaw
  of Pillow on 25 December 2026 (CVE-2026-137940, a crash in `ImageMath`): the hub never calls `ImageMath`,
  and a test fails on the day it does.

  pip-audit's own ending is not gone by, since it ends the same way for a flaw it found and for an answer
  it could not get. `.github/pip_audit.py` reads the answer pip-audit wrote down, and is red unless every
  package of the lock was answered for.
- **`image`** builds the image as a hub would build it today, with no layer kept from an earlier day, and
  reads it package by package (Anchore's grype): Debian's own in the base image, the ones the image adds,
  Cloudflare's tunnel program, the Python packages again. Red: one of them has a flaw rated high or critical
  **that has a fix**. A flaw nobody has mended yet does not turn it red, since no pin can be moved for it.
  Its log is a table: the package, the version in the image, the version that mends it, the flaw, how bad.
  What to do goes by whose package it is:

  | The package is | Move |
  | --- | --- |
  | Debian's (the type says `deb`) | Nothing, for the scan: it built that layer the same day, so the fix was not in Debian's archive for this release yet, and a later scan has it. Still red a week on: read the build's log for a package that was held back. For the hubs, see below |
  | A Go module, in `cloudflared` | Cloudflare's tunnel program, to a newer version |
  | A Python package | `backend/lock.sh --upgrade` (the `packages` job is likely red too) |

  Then a pull request, which runs the scan again, and `hubctl update` on the hubs once it is merged.

  **Where no pin can be moved yet** (the fix is in a version the image cannot be built from today), the
  finding goes in `.github/grype.yaml` with its reason and the day, and comes out again when the pin can
  move. `backend/tests/hub/test_workflows.py` refuses one without a reason.

  **The scan can be green and a hub behind.** The scan builds every layer anew, and a hub keeps the layer
  with Debian's packages from the day it built it. So Debian's packages on a hub are as old as
  `DEBIAN_NO_OLDER_THAN`, or as the hub's first build after it, and the scan cannot see that. Move the date
  when Debian mends something the hub leans on (OpenSSL, the C library, ffmpeg), and whenever another pin
  is moved.

  The first scan, on 9 December 2026, found the base image's OpenSSL and C library one Debian security fix
  behind: eleven flaws rated high, each with a fix. Docker Hub's newest build of Python 3.12 was of
  28 November and had the same packages, so there was no pin to move. That is why the image now brings
  Debian's own packages up to date when it builds that layer, and why the date is there.
- **`app-packages`** asks about the packages from pub.dev the app is built from, each at the version
  `apps/pos_app/pubspec.lock` names: the same scanner, reading the lock. Until 10 December 2026 nothing asked
  about them. Red: one of them has a flaw rated high or critical that has a fix. Its log names the package
  and the version that mends it. `flutter pub upgrade <package>` in `apps/pos_app`, the app's checks, a pull
  request, and a new build of the app for the screens once it is merged. Where the mending version is one
  `pubspec.yaml` does not allow yet, or another package holds it back, the finding goes in
  `.github/grype.yaml` like one of the image's.

  **The scanner is tried first.** Before the app's lock, the job shows the scanner a lock with one package
  that has a known flaw (dio 4.0.0), and is red if the scanner finds none. A scanner that reads no
  `pubspec.lock` any more, or knows no advisory for pub.dev, would otherwise call the app's lock clean for
  ever. A newer scanner is where that would show: in the pull request that moves its pin.

  **What it does not ask about.** Flutter and Dart themselves (`apps/pos_app/README.md`, "The Flutter the
  app is built with"), and what the packages bring along for iOS, macOS and Android (CocoaPods, Gradle),
  which no file of the repository names by version.

The scanner is other people's program, run by CI. It is held at one version and checked against its
checksum before it runs, it is given no secret, and the job's token reads the repository and does nothing
else (`backend/tests/hub/test_workflows.py`).

## What CI tries of this

On every pull request that touches the hub, CI builds the image on the restaurant's kind of processor (arm64, a
virtual machine on a Mac) and lays a hub out on that machine (`infra/hub/ci/hub-check.sh`). It does the same on
a mini PC's kind (x86-64) when something changes that may be another thing there: the image, the packages, the
compose file, the hub's scripts. What it asks of each: a database from before this layout is still read, and the
hub that starts on it brings it under the migrations; every service is held in and the networks keep them apart;
the face models are run on pictures made there, and a text's sound and PDF are made playable inside the API as
it is held in; the API's port is open on IPv4 and on nothing else; an event photo is kept by the API as it is
held in (its row in the database, its picture a file of the API's own in the hub's photos folder) and is read
back after the API started again; a backup is taken, put back and that undone; it is tried out, and one that is
broken inside is found out; the nightly timer starts its unit, and a backup started before the database is up
waits for it; an API that was left stopped is started again by the watch, which writes it down and leaves the
note a manager's app shows, which the API reads as it is held in; a way back whose terminal is closed on it ends
well all the same; the firewall is tried between three machines beside the hub (one on a network that was named,
one on none, one on a bridge of the owner's own called `br-…`); and the tunnel to the PBX opens to a stand-in
for one and refuses a machine with another host key.
`backend/tests/hub` runs `hubctl` and `bootstrap.sh` themselves against stand-ins for Docker, git and systemd.
Neither is a restaurant's hub: the first run of a new version there is watched (`hubctl status`).

The machine of a mini PC's kind runs the newest Ubuntu (26.04 at the end of 2026), which is also what a new mini
PC gets, and the other one the Ubuntu before it (24.04): a hub may have either. The newest is not the Ubuntu the
scripts were written on. Its `install` is another program than GNU's and writes a file it is handed on a pipe
only once; and a machine may make new files readable by everybody whatever the umask says (a default ACL on the
folder does that). Both were found there and not on a developer's machine:
`backend/tests/hub/test_other_machines.py` holds what was learned, and the check says at its start what the
machine makes of the umask.
