# POS hub: installing one

A hub is a small fanless Linux PC in the restaurant that runs the whole POS backend for that location: the
API the terminals talk to, PostgreSQL, printing, and sync to the cloud. A virtual machine on a Mac does as well.
Two per location is the recommended shape. This guide installs one; it takes about fifteen minutes, most of it
downloads.

## Hardware

- A fanless mini PC, x86-64, 8 GB RAM, a 128 GB or larger SSD, wired gigabit Ethernet. About $300 to $500.
- Or a virtual machine on a Mac: 8 GB of memory, a 128 GB disk, four processors, and an address of its own on the
  network ("bridged"). The steps below are the same, with Ubuntu Server for ARM on a Mac with an Apple chip. A Mac
  sleeps, updates and waits for passwords as no mini PC does: what to set on it, once, is in
  `docs/hub-on-a-mac.md`.
- Its own small UPS, shared with the switch and router. The two hubs of a location sit in different spots.
- For the phase 0 lab one hub is enough. The second hub and a Raspberry Pi witness come with the failover
  spike (`spikes/hub-failover`).

## 1. Operating system

Install Ubuntu Server, 24.04 LTS or 26.04 LTS. Download the ISO from ubuntu.com, write it to a USB stick with Rufus or
balenaEtcher, and boot the mini PC from the stick. In the installer:

- Keep the default "Ubuntu Server" (not minimized).
- Network: the wired port, DHCP. Afterwards give the hub a DHCP reservation on the router so its address
  never changes; that beats a static address typed into the hub.
- Storage: use the entire disk with the defaults. No disk encryption for the lab; the phase 1 appliance
  image adds it with TPM unlock so the hub still boots unattended.
- Profile: your name, server name `pos-hub1`, a username such as `mike`, a password.
- SSH: install the OpenSSH server, and import your SSH key from GitHub (`uwleahcim`) when offered.
- Skip the featured snaps. Reboot, remove the stick, and log in over SSH from your laptop:
  `ssh mike@pos-hub1.local` (or the address the router shows).

Debian 12 or newer works too; the script accepts Ubuntu 22.04 or newer and Debian 12 or newer. Docker comes
from Docker's own repository when it carries the release, otherwise from the distribution's packages.

## 2. Get the repository onto the hub

The hub fetches every update from GitHub by itself, with a read-only key of its own. (While the repository is public
it would get it without one. Made private one day, it is closed from then on to a hub that has none: `hubctl
update` says it cannot fetch, and the hub stays at the version it has.) On the hub:

```
sudo apt update && sudo apt install -y git openssh-server
ssh-keygen -t ed25519 -N '' -f ~/.ssh/id_ed25519 -C pos-hub1
cat ~/.ssh/id_ed25519.pub
```

Add that public key in GitHub under the repository's Settings, Deploy keys, Add deploy key (read-only).
Then:

```
git clone git@github.com:uwleahcim/pos.git ~/pos
```

Answer yes to GitHub's host key on the first connection.

## 3. Run the bootstrap

```
cd ~/pos
sudo ./infra/hub/bootstrap.sh --name pos-hub1
```

What it does, in order, each step only if missing. Run again on a hub in use, it leaves what is its owner's:
it resets no firewall rule, takes nobody's SSH password away who has no key yet, and turns neither the API's
firewall rule nor the nightly backup on by itself (`docs/hub-operations.md`).

1. Sets the hostname.
2. Installs the base packages, and Docker from Docker's own repository, with every container's log cut off
   at 100 MB.
3. Makes the hub the clock for the POS network: chrony serves time to the LAN, and keeps serving it from
   its own clock when the internet is down. Every terminal and printer syncs to the hub, which keeps the
   order log's timestamps honest. A machine that was installed on UTC, as Ubuntu Server is, is put on the
   restaurant's time.
4. Turns on unattended security updates, with a reboot (only when one is needed) at a quiet hour that goes
   by the hub's number: `pos-hub1` at 04:30, `pos-hub2` at 04:50, so the two hubs of a location are never
   down together.
5. Sets the firewall: SSH, time and discovery from the POS network only; nothing else inbound. Where the
   admin has an SSH key on the hub, SSH stops taking passwords (and says so where there is none yet).
6. Publishes the hub's name on the network (`pos-hub1.local`), and that it is a POS hub: a device being
   set up finds it by itself and nobody types its address (`docs/finding-hubs.md`).
7. Creates `/opt/pos` with a generated database password in `.env`, builds the backend image from the
   clone, starts PostgreSQL 16 and the API with Docker Compose, and waits for the API's health check.
8. Installs `hubctl`.
9. On a new hub: lets only the POS network reach the API's port, by a rule Docker heeds
   (`hubctl firewall on`), and turns on a backup every night (`hubctl backup nightly on`).

| Flag | Default | Use it when |
| --- | --- | --- |
| `--name` | `pos-hub1` | The second hub: `--name pos-hub2`. Lowercase letters, digits and hyphens |
| `--lan` | detected from the default route | The hub has several networks, or detection picks the wrong one |
| `--ssh-from` | the LAN | You manage the hub from another subnet or a VPN. Without it you lock yourself out of SSH (the console still works) |
| `--admin` | the user running sudo | Another user should be in the docker group |
| `--src` | the clone the script runs from | The clone lives somewhere else |
| `--reboot-at` | by the hub's number: 04:30, 04:50, ... | A different quiet hour (`05:10`), or `never` |
| `--keep-ssh-passwords` | off | SSH should go on taking passwords although the admin has a key on the hub |

## 4. Check it

On the hub, `hubctl status` shows the services, the API health, the time source, the disk and the CPU
temperature. From a laptop on the same network:

```
curl http://pos-hub1.local:8000/health
```

answers `{"status":"ok","cursor":0}`. Windows laptops need Bonjour (comes with iTunes) for `.local`
names; the address works everywhere. Run the backend's own test suite against the hub's clone with
`hubctl logs api` open in another window if anything looks off.

## Where things live

| What | Where |
| --- | --- |
| Secrets (database password, node name) and `POS_PRINTERS` | `/opt/pos/.env`, readable by root only |
| `POS_LOCATION` (the restaurant's name in texts to customers, and at the top of the guest's bill until a manager types the restaurant's details under Location settings: `docs/restaurant-details.md`) and `POS_MESSAGING` (always `log`: the texts go out through Twilio once a manager types the account in the app, not through this file; see `docs/texts.md`) | `/opt/pos/.env`, optional |
| `POS_TIMEZONE` (the restaurant's time zone, `America/New_York` unless set: menu hours, the day order numbers count through, "today" for a caller's order, the times on tickets and in texts) | `/opt/pos/.env`, optional |
| The link to the PBX for desk phones (`POS_PBX_SSH`, `POS_AMI_HOST`, `POS_AMI_USER`, `POS_AMI_SECRET`, and `pbx` among `COMPOSE_PROFILES`; see `docs/desk-phones.md`), written by `hubctl pbx link` | `/opt/pos/.env`, optional |
| The hub's SSH key for the PBX (on the PBX it may open the tunnel to the manager port and nothing else: `docs/desk-phones.md`, "Limiting the hub's key") and the PBX's host key | `/opt/pos/pbx/`, made by `hubctl pbx key` |
| The PBX whose call recordings the hub reads (`POS_PBX_RECORDINGS`; see `docs/call-recordings.md`), written by `hubctl pbx recordings link` | `/opt/pos/.env`, optional |
| The hub's key for those recordings (a key of its own: on the PBX it may run one program that lists and hands over recordings) and the PBX's host key | `/opt/pos/pbx-recordings/`, made by `hubctl pbx recordings link` |
| The keys a manager typed in the app (Location › Keys and connections; `docs/hub-keys.md`): the map service's, Google's, GloriaFood's key for asking and its key for pushes, the Cloudflare Tunnel's token, Apple's push key. Each takes the place of the one in `/opt/pos/.env` below, until `hubctl` is told a key again | Sealed in the database (table `hub_key`); the secret that opens them is `POS_SECRET`, or else the hub's own in the Docker volume `pos_pos-keys` |
| The hub's certificate for https and its key (`docs/tls.md`), under the location's authority made from the same secret; made again by the hub itself when it is due. The names it is for (`POS_TLS_NAMES`, written by `hubctl update` and `hubctl tls names`; `POS_TLS_ALSO` adds names of the owner's own) | The Docker volume `pos_pos-keys` (`/keys/tls`), part of no backup; the names in `/opt/pos/.env` |
| The staff's face templates (`docs/face-signin.md`) | Sealed in the database (table `staff_face`) with a key made from the same secret (`docs/security.md`, "Keys") |
| The staff and their PINs, kept by a manager in the app (Location › Staff and PINs; `docs/staff.md`). Until the first change made there, the staff are `POS_STAFF` in `/opt/pos/.env` (`id:name:role:pin`, comma-separated) or, with no such line, the demo staff; after it that line is not read | The database (table `staff_member`), each PIN as a salted hash |
| The map service's key for the delivery fee's distance lookup (`POS_MAPS`, `POS_MAPS_KEY`; see `docs/delivery.md`), written by `hubctl maps key` | `/opt/pos/.env`, optional |
| Google's key for the same lookup when the first service gives no distance, and for the list of addresses while typing where a manager turned that on (`POS_MAPS_GOOGLE_KEY`; see "A second map service" and "A list of addresses while typing" in `docs/delivery.md`; `POS_MAPS_SUGGEST_MONTHLY` is the most the list asks Google in a month, 9,500 unless set), written by `hubctl maps google` | `/opt/pos/.env`, optional |
| Mapbox's and Azure Maps' keys, for the list of addresses while typing and for the drive, where they are not typed in the app (`POS_MAPS_MAPBOX_KEY`, `POS_MAPS_AZURE_KEY`), and the most each is asked: in a month for the list (`POS_MAPS_MAPBOX_MONTHLY`, `POS_MAPS_AZURE_MONTHLY`; 95,000 and 47,500 unless set) and in a day for the drive (`POS_MAPS_MAPBOX_ROUTES_DAILY`, `POS_MAPS_MAPBOX_TRAFFIC_DAILY`, `POS_MAPS_AZURE_ROUTES_DAILY`, `POS_MAPS_AZURE_TRAFFIC_DAILY`; 500 and 15 unless set). See "The most each is asked in a day" and "A list of addresses while typing" in `docs/delivery.md` | `/opt/pos/.env`, optional |
| GloriaFood's key for online orders (`POS_GLORIAFOOD_KEY`; see `docs/online-orders.md`), written by `hubctl online key` | `/opt/pos/.env`, optional |
| The key GloriaFood's own pushes carry (`POS_GLORIAFOOD_PUSH_KEY`; "Push" in `docs/online-orders.md`), written by `hubctl online push key` | `/opt/pos/.env`, optional |
| The Cloudflare Tunnel's token, the way in for those pushes (`POS_TUNNEL_TOKEN`), written by `hubctl online tunnel token`; `POS_TUNNEL_IMAGE` names another image to take Cloudflare's program from than the version `backend/Dockerfile` names (`docs/hub-operations.md`, "Moving the pins") | `/opt/pos/.env`, optional |
| Which networks reach the API's port (`POS_API_FROM`), written by `hubctl firewall on`; how many backups are kept (`POS_BACKUPS_KEEP`, 14 unless set); the most memory the API and the database may take (`POS_API_MEMORY`, `POS_DB_MEMORY`, 2 GB each unless set); the most connections the hub's one pool opens to the database (`POS_DB_POOL`, 16 unless set; `docs/hub-reliability.md`) | `/opt/pos/.env`, optional |
| What the hub's program hands the push door (a fingerprint of the key for pushes) and the tunnel (its token), and how the tunnel says it stands | Docker volumes `pos_pos-door` and `pos_pos-tunnel`; written anew at every start, part of no backup |
| The event photos (the picture a screen takes of whoever is at it with a void, a discount, a payment; `docs/hub-operations.md`, "Event photos"): kept 30 days and 100,000 at the most, unless `POS_PHOTOS_DAYS` (90 at the most) or `POS_PHOTOS_KEEP` in `/opt/pos/.env` say otherwise | What is known of each in the database (table `event_photo`); the pictures in `/opt/pos/photos/`, the API's own user's alone, part of no backup |
| The papers that wait for a printer, and the day's order numbers | The database (tables `print_job`, `order_number`), so a restart keeps them (`docs/hub-operations.md`, "What a restart keeps") |
| The code the hub runs | `/opt/pos/src`, a link to the clone |
| PostgreSQL data | Docker volume `pos_pos-db` |
| What the watch did (`watch.log`), what the API said last before it was started again (`last-words.log`), what the last update, way back or restore said (`hubctl.log`) | `/opt/pos/`, root's alone |
| How the machine is: the disk, the newest backup, when the hub was started again. The watch writes it every minute, for the app of a manager (`docs/hub-operations.md`, "What a manager sees of it in the app"); the API only reads it | `/opt/pos/machine/state.json` |
| Backups from `hubctl backup` | `/var/backups/pos/`, root's alone; on this hub's own disk, and gone with it |
| Copies of the whole hub from `hubctl copies`, one an hour (`docs/hub-copies.md`) | On a Mac of the restaurant, locked, in the folder `POS copies`. The recovery key that opens them, where they go and what each Mac has: `/opt/pos/copies/`, root's alone |
| The version from before the last update, for `hubctl rollback` | The image `pos-backend:previous`, and the commit it was built from in `/opt/pos/previous-commit` |
| Compose file | `infra/hub/docker-compose.yml` in the clone |

## Day to day

| Command | Does |
| --- | --- |
| `hubctl status` | Services, API health and why it is down when it is, how the last update ended, what the watch did last, which migration the database has (`docs/migrations.md`), how many event photos the hub keeps, whether the change-over line `POS_UNSIGNED_SCREENS` is in (`docs/security.md`), time, disk, the newest backup and whether it could be read back, temperature |
| `hubctl logs api` | Follow the API log (`db` for PostgreSQL), each line with the hub's own time |
| `hubctl update` | Back the database up, pull the clone, rebuild the image, restart what changed and wait for the API; when it does not come up, go back to the version before (`docs/hub-operations.md`, "Updating"). It goes on when the window it was typed in is closed. The first build with face sign-in downloads its two models, about 290 MB, once (`docs/face-signin.md`) |
| `hubctl rollback` | Back to the version from before the last update; the database stays as it is |
| `hubctl restart` / `hubctl restart tunnel` | Start what does not run, take what was changed by hand in `/opt/pos/.env`, and start the API (or the service named) again; the database is left alone |
| `hubctl watch` / `off` / `on` | What the watch did last: it looks at the hub every minute and starts again what stopped (`docs/hub-operations.md`, "The watch") / turn it off, to stop a service on purpose / on again |
| `hubctl backup` | A compressed SQL dump of the database, whole or not there; `list` shows them, `nightly on` makes one every night, `try` says whether the newest can be put back |
| `hubctl restore latest` | Put the database back to a backup, after asking; `hubctl restore undo` takes that back |
| `hubctl copies to mike@mikes-mac.local` | A copy of the whole hub to that Mac every hour, locked with a recovery key that goes on paper; `hubctl copies` says how they stand (`docs/hub-copies.md`) |
| `hubctl copies back mike@mikes-mac.local` | On a new computer: it becomes the hub that is gone, from its last copy |
| `hubctl firewall status` / `on 172.19.1.0/24` / `off` | Which networks reach the API's port, and which addresses did in the last day / only these from now on / everybody who reaches the hub, as before |
| `hubctl psql` | A database shell |
| `hubctl staff` | Everybody on the staff: id, name, role and where their PIN is from, never the PIN; and whether the list is kept in the app or is still the hub's own (`docs/staff.md`) |
| `hubctl staff pin Mike` | A new PIN for somebody, by name or id, when no manager can sign in any more: asks for it twice without showing it; it works within a minute, with no restart |
| `hubctl screens` | Every screen enrolled with a key of its own, live and revoked, who enrolled each and when it was last heard from, and the rule (`docs/screens.md`) |
| `hubctl screens revoke ipad1` | A screen's key taken back, by name or id: a lost iPad is turned away from its next call on |
| `hubctl screens rule on` | Enrolled screens only: a screen without a key is turned away (`off` lets every screen in again, as before) |
| `hubctl printers kitchen=172.19.1.162/escpos,bar=172.19.1.14/star` | Seed the printers a fired order prints to (writes `POS_PRINTERS` to `.env`, restarts the API); a manager sets them from the app under Location settings › Printers, which wins once saved (`docs/printing.md`) |
| `hubctl menu import` | List what the bundled menu files would change in the hub's menu after an update: what they would add (a shelf of bottles, say), which categories they would move to another menu (the drinks to their own, `docs/menus.md`) which dishes would take the Chinese names, kitchen labels and stations the original POS had (`docs/original-pos.md`) and which prices they would move (only prices still at the online export's); `--apply` does it and keeps every change made in the menu editor |
| `hubctl print 172.19.1.162 demo` | Send the demo kitchen ticket to an Ethernet printer (`drawer` kicks the drawer; add `star` for a Star printer in StarPRNT mode) |
| `hubctl print 172.19.1.162 identify` | What the printer at that address is (Epson, Star, something else) and each answer it gave; prints nothing on paper (`docs/printing.md`) |
| `hubctl pbx key` | This hub's public key for the PBX (made on first use) and the command that adds it to the PBX's `authorized_keys` by hand |
| `hubctl pbx link root@freepbx.chinasky.org` | Link the hub to the PBX for desk phones: puts the hub's key on the PBX (its root password once), asks for the AMI secret, starts the SSH tunnel and the watcher and waits until the hub reaches the PBX (`docs/desk-phones.md`) |
| `hubctl pbx status` / `hubctl pbx tail` | How the tunnel and the watcher stand, and whether the hub's key may do anything on the PBX besides open the tunnel / each call as a desk phone answers it, live |
| `hubctl pbx unlink` | Stop the tunnel and forget the link |
| `hubctl pbx recordings link` | Let the hub read the PBX's call recordings, so a phone order shows its calls: puts two small programs in `/usr/local/sbin` on the PBX and one line for the hub's recordings key in its `authorized_keys`; no PBX setting is changed (`docs/call-recordings.md`) |
| `hubctl pbx recordings status` | Whether the hub reads the recordings, how many calls it knows, what the PBX has to read them with, whether the stereo step is in place |
| `hubctl pbx recordings unlink` | The hub stops reading the recordings; says what to take off the PBX by hand |
| `hubctl maps key` | Put a map service's key on the hub, so a delivery's distance is looked up from its address (`docs/delivery.md`); it asks for the key and does not show it |
| `hubctl maps google` | Put a Google Maps key on the hub the same way: Google is asked when the first service gives no distance ("A second map service" in `docs/delivery.md`) |
| `hubctl maps status` / `hubctl maps test "12 Elm St, Winchester MA"` | Whether the hub has a key, how often it asked each service today, whether live traffic is on, and whether the list of addresses while typing asks Google and how often it did today / how far an address is, the fee it falls in and which service answered, and with live traffic on how long the drive is right now |
| `hubctl maps test google "12 Elm St, Winchester MA"` | Ask Google alone, to try its key |
| `hubctl maps forget` / `hubctl maps forget google` | Remove the first service's key / remove Google's. With neither, nothing is looked up, and the fee is picked by hand |
| `hubctl online key` | Put the restaurant's GloriaFood key on the hub, so accepted online orders go on the POS by themselves (`docs/online-orders.md`); it asks for the key and does not show it |
| `hubctl online status` / `hubctl online fetch` | Whether the hub has the key, when GloriaFood last answered, today's online orders and the ones to look at / ask GloriaFood now instead of within the minute |
| `hubctl online show 123456` | One online order as GloriaFood sent it, by its number, without the customer: for looking at one that went on wrong |
| `hubctl online forget` | Remove the key: the hub asks nobody, and the orders already on the POS stay |
| `hubctl online push key` | Put the key GloriaFood's own pushes carry on the hub, which opens the push door for it, so an order is on the POS the moment it is accepted ("Push" in `docs/online-orders.md`); Enter alone and the hub makes the key and shows it once |
| `hubctl online push test` / `hubctl online push test https://orders.example.com/online/push` | An empty push through the door / through the whole way in from outside; says whether it got in and puts nothing on the POS |
| `hubctl online push forget` | Remove that key and the tunnel's token: the door is shut and the tunnel closed, and the hub only asks |
| `hubctl online tunnel token` / `status` / `forget` | Put a Cloudflare Tunnel's token on the hub, the way in for pushes, and wait until the tunnel has reached Cloudflare / whether it is connected / close it and remove the token |

The keys of the `maps` and `online` commands, the tunnel's token among them, can be typed in the app instead
(Location › Keys and connections, `docs/hub-keys.md`).

## Ports

| Port | Who may reach it | What |
| --- | --- | --- |
| 22/tcp | `--ssh-from` (the LAN) | SSH |
| 8000/tcp | the networks named to `hubctl firewall on` (a new hub: the LAN); every address that reaches the hub until then | The POS API |
| 123/udp | the LAN | Time |
| 5353/udp | the LAN | Name discovery (`pos-hub1.local`), and the screens finding the hub (`docs/finding-hubs.md`) |
| 5432/tcp | the hub itself | PostgreSQL; the standby hub gets its own rule in the failover spike |
| 8090/tcp | the hub itself (the LAN only with `POS_DOOR_BIND=0.0.0.0`) | The push door for online orders: one call, and nothing else of the POS; shut until the hub has a key for pushes (`docs/online-orders.md`) |

The link to the PBX opens nothing inbound: it is an SSH connection from the hub out to the PBX (`hubctl pbx link`).
Neither does the tunnel for online orders: the hub calls out to Cloudflare, and pushes come down that line to
the door (`hubctl online tunnel token`). Never forward a port from the internet to 8000.

## Phase 0 only

- The order log lives in the hub's PostgreSQL (`ops` table, created on first start), so `hubctl update`
  and reboots keep every order. `hubctl backup` dumps it; replication to the second hub is the failover spike.
- Docker publishes its ports past ufw, so ufw's own rule for the API port holds nothing. The rule that
  does is `hubctl firewall on <networks>` (`docs/hub-operations.md`, "Who reaches the hub"): a new hub has
  it from the bootstrap, a hub installed before 2026-12 once somebody types it.
- No disk encryption, no UPS agent and no monitoring agent yet; they come with the appliance image.
- Updates are `hubctl update`; the staged release process (test location first, standby before primary)
  arrives with the cloud in phase 2.

## The second hub

Same steps with `--name pos-hub2`. The failover spike then sets up streaming replication between the two
and the witness vote. Nothing in this guide depends on it.

## Troubleshooting

| Symptom | Cause | Fix |
| --- | --- | --- |
| The hostname came out as `Ubuntu` | A bug in the first version of the script | `git -C ~/pos pull` and run the bootstrap again |
| `hubctl` says permission denied | An old copy of hubctl ran without root | `git -C ~/pos pull` and run the bootstrap again; hubctl now uses sudo itself |
| Locked out of SSH after the script | Your laptop is not on the LAN the script detected | Log in on the hub's console and run the script again with `--ssh-from` |
| SSH asks for no password any more and refuses yours | The admin has a key on the hub, so the script turned passwords off | Sign in with the key; or on the console run the script again with `--keep-ssh-passwords` |
| A screen cannot reach the hub right after `hubctl firewall on` | It is on a network that was not named | `sudo hubctl firewall off`, then `on` again with its network too |
| `hubctl update` says the hub went back to the version before | The new version's API did not come up | Nothing is lost: the hub runs as before. The new version's last words are above that line; send them to the thread |
| `docker compose build` fails downloading packages | No internet on the hub, or a proxy | Check `curl -I https://pypi.org` on the hub; run the script again once it works |
| The API never becomes healthy | The container crashed | `hubctl status` says why and shows its last lines; send them to the thread |
| `pos-hub1.local` does not resolve | The laptop lacks mDNS (Windows without Bonjour) | Use the address from `hubctl status` |
| Time is not syncing | The hub has no internet and no other time source | Expected offline: the hub keeps its own clock and still serves the network; it corrects itself when the line is back |

The second hub, replication and takeover: see `FAILOVER.md`.
