# Keeping a hub

How a hub's database is backed up and put back, how a hub is updated and how it goes back from an update, who
reaches it, what holds its services in, and how the versions it is built from are moved. Installing one is
`infra/hub/README.md`; what the hub does when something beside it fails is `docs/hub-reliability.md`.

Every command here is typed on the hub (or over SSH to it). `hubctl` asks for sudo itself.

| | |
| --- | --- |
| `hubctl backup` | A backup now |
| `hubctl backup list` | The backups there are |
| `hubctl backup nightly on` / `off` / `status` | One every night |
| `hubctl restore latest` / `hubctl restore <file>` | The database put back to a backup |
| `hubctl restore undo` | What the hub had before that restore, put back |
| `hubctl update` | The newest version, with a backup first and a way back |
| `hubctl rollback` | The version from before the last update |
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

One locked file of all four, to copy away after any of them changes:

```
sudo tar -cz -C / opt/pos/.env opt/pos/apns opt/pos/pbx opt/pos/pbx-recordings \
  var/lib/docker/volumes/pos_pos-keys/_data/vault.key | age -r age1... -o pos-hub-keys.tgz.age
```

(A hub with `POS_SECRET` in its file may have no `vault.key`: leave that path out there.)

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
4. **The image is built**, and the one that ran is kept as `pos-backend:previous`, with the commit it was
   built from in `/opt/pos/previous-commit`. A build that fails changes nothing: the hub runs on as it was.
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

## Who reaches the hub

Three things decide it: the hub's firewall (ufw), a rule for the API's port that Docker heeds, and SSH.

**The API's port, 8000.** Docker publishes a service's port by rules of its own, ahead of ufw's: the line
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
are never down together. `--reboot-at 05:10` names another time, `--reboot-at never` none.

## The hub's containers

`infra/hub/docker-compose.yml`. Four services run all the time (the database, the API, the push door, the
tunnel's keeper) and one when desk phones are linked (the tunnel to the PBX).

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

**The folders that hold keys** (`/opt/pos/apns`, `pbx`, `pbx-recordings`) are the API's own user's and nobody
else's (`0700`, user 10001). An update sees to it.

## What hubctl takes from you

- **A secret is kept as it was typed.** A value with a `$`, a quote, a `#` or a space in it is written to
  `/opt/pos/.env` so that Docker Compose reads back exactly that. Before, the PBX's secret `pa$word` reached the
  API as `pa`, and the phones did not link. A secret already in the file is kept as it is when Enter alone
  is pressed.
- **The PBX is named `user@host`** and nothing else, and the manager interface's user is a plain name: what is
  typed goes into an `ssh` command and into the hub's file.
- **A test push goes out as JSON** whatever the screen is called, and a key taken off the app is named to the
  database beside the statement, never pasted into it.
- **Whatever `hubctl` writes is root's alone** unless it says otherwise.

## Moving the pins

What a hub is built from is named by version and by checksum, so the image a hub builds today is the one
that was tested, and the one another hub builds next month. Nothing of it moves by itself. Each pin is moved
in a pull request, which CI tries on a real hub layout before it reaches a restaurant. (One thing has no pin:
the handful of Debian packages the image adds, a font, the ssh client, ffmpeg and poppler, are that Debian
release's own on the day a hub builds, its security fixes among them.)

| What | Where it is named | Moving it |
| --- | --- | --- |
| The Python packages | `backend/requirements.lock` (the image) and `requirements-dev.lock` (the tests) | `backend/lock.sh --upgrade` writes both again from what PyPI has today; `backend/lock.sh` alone after a change to `pyproject.toml` |
| Python itself | `backend/Dockerfile`, `python:<version>-slim-...@sha256:...`, three times | The new tag and the digest Docker Hub shows for it, in all three lines |
| PostgreSQL | `infra/hub/docker-compose.yml`, `postgres:16.<n>-alpine...@sha256:...` | A newer 16.x the same way. Version 17 is not a new pin: it needs the database moved |
| Cloudflare's tunnel program | `backend/Dockerfile`, `CLOUDFLARED_IMAGE` | Cloudflare keeps a version working for a year: at least that often. `POS_TUNNEL_IMAGE=cloudflare/cloudflared:<version>` in `/opt/pos/.env` moves one hub ahead of the pin |
| The face models | `backend/Dockerfile`, by their SHA-256 | They do not change |
| GitHub's actions | `.github/workflows/*.yml`, each by its commit with its release beside it | The commit GitHub shows for the newer release's tag, and the comment with it |

**When the `audit` workflow is red** (it asks the Python advisory database about both locks every Monday, and
whenever a lock changes): a package the hub runs on has a known flaw at the version locked. Its log names the
package and the version that mends it. `backend/lock.sh --upgrade`, the tests, a pull request, and
`hubctl update` on the hubs once it is merged.

## What CI tries of this

On every pull request that touches the hub, CI lays a hub out on a machine of its own from the image it just
built (`infra/hub/ci/hub-check.sh`): a database from before this layout is still read, and the hub that
starts on it brings it under the migrations; every service is held in and the networks keep them apart; the face models are run on pictures made there, and a text's sound and
PDF are made playable inside the API as it is held in; the API's port is open on IPv4 and on nothing else; a
backup is taken, put back and that undone; the nightly timer starts its unit, and a backup started before the
database is up waits for it; the firewall is tried between three machines beside the hub (one on a network
that was named, one on none, one on a bridge of the owner's own called `br-…`); and the tunnel to the PBX
opens to a stand-in for one and refuses a machine with another host key.
`backend/tests/hub` runs `hubctl` and `bootstrap.sh` themselves against stand-ins for Docker, git and systemd.
Neither is a restaurant's hub: the first run of a new version there is watched (`hubctl status`).

CI's machines run the newest Ubuntu (26.04 at the end of 2026), which is also what a new mini PC gets, and it
is not the Ubuntu the scripts were written on. Its `install` is another program than GNU's and writes a file
it is handed on a pipe only once; and a machine may make new files readable by everybody whatever the umask
says (a default ACL on the folder does that). Both were found there and not on a developer's machine:
`backend/tests/hub/test_other_machines.py` holds what was learned, and the check says at its start what the
machine makes of the umask.
