# A copy of the whole hub on another computer

The night's backups are on the hub's own disk and go with it: when that disk dies, when the computer is stolen,
when somebody deletes the virtual machine the hub runs in. So the hub sends **a copy of its whole self every hour**
to a Mac of the restaurant, locked, and **one command makes a new computer that hub again**: every order, the guests,
the staff, the menu, the settings and the keys, as they were at the last copy. What is lost is what was rung since: an
hour at the most, as long as that Mac was on.

It was tried in December 2026 on a made-up hub with a year of 108,000 orders. The hub was killed and its disk thrown
away, and the command made a new one in 50 seconds, the same to the last byte.

It is off until somebody turns it on, since only a person can say which Mac.

## Turning it on

1. **Pick a Mac** that is on while the restaurant is open, on the restaurant's network, with some gigabytes free.
   **Not the Mac that the hub itself runs on** (`hub-on-a-mac.md`): the two would go together.
2. **On that Mac:** System Settings, General, Sharing, the ⓘ beside **Remote Login**, and turn it on. Under **Allow
   access for** pick **Only these users** and yourself. The page then shows a line such as `ssh mike@mikes-mac.local`.
3. **On the hub**, with what stood after the `ssh`:

   ```
   sudo hubctl copies to mike@mikes-mac.local
   ```

   It asks for the password you sign in with on that Mac, this once, and does not keep it.
4. **It shows the recovery key**, four times four letters and digits, and has you type it back. Write it on paper and
   put it where you keep what matters, or into your password manager. **Without that key nobody opens a copy**, not you
   either, and the hub that knows it is the one that will be gone.

The first copy goes at once, and the command says when it is there. For a second Mac type the same with the other
Mac's name: the key stays the one you have. A laptop that goes home with you in the evening is a good second one. What
burns down in the restaurant is not at your house.

**Afterwards nobody has to think of it:**

- **A copy goes every hour**, at about a quarter past. It is made slowly on purpose, in a minute or two, so that no
  screen feels it ("What it costs the hub" below).
- **When the Mac is off or asleep** the hub tries again the next hour, and the newest copy goes once it answers.
- **The last copy of each day stays for two weeks, and the last one of each month for a year** before that. The older
  ones go by themselves. That is 26 files at the most, in the folder **POS copies** in your home folder on that Mac.
  Leave the folder where it is and named as it is.
- **How it stands:** `sudo hubctl copies`, the line `copies:` of `hubctl status`, and in the app, for a manager,
  behind the cloud: "copied to another computer today 11:17 AM". Once no copy has got anywhere for three days a red dot
  stands on the cloud. (Three, so that a Mac that is off over a weekend is no alarm.)

## When the hub is gone

In this order:

1. **Turn the old one off for good**, if it still runs at all, and never on again. Two of them would both take the
   online orders and both print them.
2. **A computer in its place.** The one at hand is good enough: a mini PC, or a new virtual machine on another Mac.
   Install it as any hub (`infra/hub/README.md`), **under the name of the one that is gone**. That takes a quarter of
   an hour, most of it downloads. If you can, have the router give it the old one's address: then the screens find it
   where they look.

   ```
   sudo ./infra/hub/bootstrap.sh --name pos-hub1
   ```

   It asks for a new owner and a PIN. They are only for a hub that starts from nothing, and are gone in a minute.
3. **Make it the hub:**

   ```
   sudo hubctl copies back mike@mikes-mac.local
   ```

   It asks for that Mac's password and for the recovery key, says which hub the copy is of and from when, and asks
   once more. Then it takes less than a minute.
4. **Look:** `sudo hubctl status` on the hub, then a screen. Sign in with your own PIN. Where the new computer has
   another address than the old one, each screen needs it once (Settings, or a tap on the hub it finds there).

It sends copies from then on by itself, to the same Macs, under a name of its own (`pos-hub1_2-...`), so the last
ones of the hub that is gone stay beside them.

**What is there again:** every order and payment, the guests, the menu, the staff and their PINs and faces, all the
settings, the keys (online orders, texts, maps, Apple's, the link to the PBX), which networks reach the hub. No screen
has to be set up anew: the new computer has the keys that the screens know the old one by.

**What is not:**

| | |
| --- | --- |
| What was rung after the last copy | An open check of that hour is rung again, from the tickets in the kitchen |
| An online order that came after it | GloriaFood hands an order over once. It is in GloriaFood's app and on its ticket, and is rung by hand |
| Order numbers | The day's numbers go on from the copy, so one that was given after it is given again |
| A ticket that waited for its printer in the very minute of the copy | It prints once more |
| The pictures taken of whoever is at a screen for a void, a discount, a payment | The steps are there, their pictures are not ("The event photos" below) |
| The old POS, if the hub read it over a cable or from a folder | `sudo hubctl oldpos on` again: that is this computer's own |

**It was the wrong copy, or the old hub lives after all:** `sudo hubctl restore undo` makes the new computer what it
was before, its own keys with it.

If the old hub still answers, `copies back` says at which address and changes nothing.

### An older copy, and one on a stick

```
sudo hubctl copies back mike@mikes-mac.local pos-hub1                       # when copies of several hubs are there
sudo hubctl copies back mike@mikes-mac.local pos-hub1-20261215-231502.age   # that one, by its name in the folder
sudo hubctl copies back /home/mike/pos-hub1-20261215-231502.age             # a file that is on this computer
```

Where the hub is well and only its orders should go back to a moment, that is `sudo hubctl restore`
(`hub-operations.md`, "Putting a backup back").

## The recovery key

- `sudo hubctl copies key` shows it again for as long as the hub lives, and has it typed back again. The hub keeps it
  (`/opt/pos/copies/key`, root's alone) because it locks a copy every hour.
- It has no 0, 1, I, L, O or Q, so nothing in it can be taken for something else. Small letters will do, and it goes
  without the dashes too.
- **Whoever has the key and a copy has the restaurant's books**: the customers with their numbers and addresses, and the
  keys of every service. The key does not belong on the Mac that has the copies.
- Somebody saw it? `sudo rm /opt/pos/copies/key /opt/pos/copies/typed`, then `sudo hubctl copies to` with the same Mac
  makes a new one. The copies from before still open with the old one: delete them once there is a new one.

**A copy opens without any hub.** The lock is that of [age](https://age-encryption.org), a free program for every
kind of computer (on a Mac `brew install age`). It asks for a passphrase, which is the recovery key as it stands on
the paper, with its dashes and in capitals:

```
age -d pos-hub1-20261227-111502.age > copy.tar
tar -xf copy.tar
```

| In it | |
| --- | --- |
| `about` | Which hub, when, and what addresses it had |
| `pos-20261227-111502.sql.gz` | The whole database, as `hubctl backup` writes it: plain SQL, for any PostgreSQL |
| `env` | The hub's file of secrets, `/opt/pos/.env` |
| `keys.tar` | The secret that the keys typed in the app and the staff's faces are sealed with, and the hub's certificate |
| `folders.tar` | Apple's push key, the hub's keys for the PBX, and what the copies themselves need |

## What the hub may do on that Mac

`hubctl copies to` puts two things there, both in your home folder: a short program (`.pos-copies/pos-copies`) and one
line in `.ssh/authorized_keys` that lets the hub's key run that program and nothing else. The key opens no window,
reads no file of yours and forwards nothing.

**It brings copies, reads none back and takes none away.** A new copy must be newer than the ones that are there, and
not of a day to come. So neither somebody who broke into the hub nor a hub whose clock is wrong can push out the
copies of the days before. Reading one takes that Mac's password, and opening it the recovery key. The program leaves
a gigabyte free on the Mac's disk.

**Remote Login itself** lets whoever knows that Mac's password sign in over the restaurant's network. That is why it
is on for you alone, with a good password.

**The copies are locked, so the folder may go wherever that Mac's own backup goes**, to an online one as well. That is
the way to have one out of the house when no laptop goes home.

**No more copies:** `sudo hubctl copies off` (with a Mac's name, only to that one). The ones that are there stay. On
the Mac, delete the folder `.pos-copies` and the line in `.ssh/authorized_keys` that ends in `pos-copies-` and the
hub's name.

## When it says that something is wrong

`sudo hubctl copies` says of each Mac what it has, and what was wrong the last time:

| It says | What to do |
| --- | --- |
| it did not answer | The Mac is off, asleep, or on another network. If it sleeps while the restaurant is open: System Settings, Energy (on a laptop Battery, Options), **Wake for network access** |
| another computer answers there than before | The Mac was set up anew, or another one has its name now. `sudo ssh-keygen -R mikes-mac.local -f /opt/pos/copies/known_hosts`, then `sudo hubctl copies to` once more |
| it does not take the hub's key any more | The line is gone from that Mac: `sudo hubctl copies to` once more |
| (as it is set up) ... has what it needs, and does not let the hub in with the hub's own key | Your password got in and the hub's key did not. Under it is what ssh says of it. On that Mac: may others write to your home folder? `chmod go-w ~ ~/.ssh` there, then once more |
| there is not the room for it on that computer's disk | Make room there |
| there is a newer one here already (is the hub's clock right?) | The hub's clock is behind, or was ahead: the line `time:` of `sudo hubctl status`. (For one hour in November, when the clocks go back, it may say so with nothing wrong) |
| it did not get there whole | The network broke off. The next hour sends it again |
| No new one could be made | It says why: the database is down, or the hub's own disk is full |

An update, a way back or a restore that is typed while a copy is being made says so and waits until the hub's database
is read, a minute or two. `sudo hubctl restart` waits for nothing.

## What it costs the hub

Reading a year of 108,000 orders, locking it and trying it out is work for one processor for about half a minute. Done
at full speed on a hub with two processors, with twenty screens at work, a tap took 0.8 seconds instead of 0.05 for as
long as the copy was being made, and now and then four. So the copy may use a quarter of one processor and gives way
to everything else: that year takes a minute and a half, and a tap takes 0.07 seconds meanwhile. (Measured in December
2026, with more taps in a minute than a full house makes.)

On the hub's own disk one copy waits, the newest, and while the next is made there is room for two more of its size.
What the hub writes and sends grows with the years, by some 100 MB a copy for a year like that one.

## The event photos

They are pictures of the staff, up to some three gigabytes, kept for thirty days, and in no copy. Who wants them away
from the hub all the same locks them with the same program (`sudo apt install age` on the hub; it asks for a
passphrase, which may be the recovery key):

```
sudo tar -c -C /opt/pos photos | age -p > pos-photos.tar.age
```

Back on a hub: `age -d pos-photos.tar.age | sudo tar -x -C /opt/pos`, then `sudo chown -R 10001:10001 /opt/pos/photos`,
so that every picture is the API's own to read.

## What it is not

**Not a second hub.** Until a new one is up the restaurant has none, and the screens do without it for as long
(`offline-runbook.md`). A second hub that takes over within seconds is `infra/hub/FAILOVER.md`.

**Not the night's backup** either, which stays (`hub-operations.md`, "Backups"): that one is for a hub that is well and
should go back to yesterday.

## Where the code is

| | |
| --- | --- |
| `infra/hub/copies/copies.sh` | What `hubctl copies` does: `hubctl` reads it in |
| `infra/hub/copies/pos-copies` | What runs on the Mac: plain `sh`, with nothing that only a Mac or only Linux has |
| `backend/src/pos/copies.py` | The lock: age's format, with the recovery key as the passphrase. And whether a copy is worth sending: it is opened again, every part has to be in it, and its database has to unpack and be whole |
| `/opt/pos/copies/` on the hub | The key, where the copies go, the hub's SSH key for it, what each Mac has. The first lines of `copies.sh` say which file is what |
| `pos-copies.timer` | Every hour, and at once after a start of the machine that missed one |
| `backend/tests/test_copies.py`, `backend/tests/hub/test_copies.py`, `backend/tests/hub/test_copies_there.py` | The lock; the hub's side and a Mac's together; the Mac's by itself, in every `sh` there is |
| `infra/hub/ci/hub-check.sh` | The whole of it for real, with every change to the hub: a copy sent, the hub destroyed, a new one made from it, and that undone |

**What a copy is made with** (`docker run`, in `copies.sh`): the database is read by a `pg_dump` in a container of its
own, on the network of the database's container, so that `--cpus` holds it back and the database with it: PostgreSQL
hands out no more than is taken. The containers keep no log (`--log-driver none`): Docker's would hold every copy, once
of it unlocked, on the hub's disk and four times its size. While the database is read, `/run/pos-copy.lock` keeps out
what would change it (`copy_read` in `hubctl`); the lock on the whole hub is let go of before that, so the watch looks
on (`docs/hub-operations.md`, "The watch").

A change to `pos-copies` reaches a Mac only when somebody types `sudo hubctl copies to` again: the hub cannot change
what runs there, on purpose. So a new hub goes on with an old one of it: `about` says which version a Mac has.
