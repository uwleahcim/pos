#!/usr/bin/env bash
# A hub on a throwaway machine (CI's runner), from the image just built, asked what a hub in a restaurant is
# asked (docs/hub-operations.md): its services held in and kept apart, a database from before this layout
# still read, the face models and a text's files run for real, an event photo kept through a restart, a backup
# taken, tried out, put back and undone, the nightly timer, the watch that starts a stopped API again, a way
# back that goes on when its terminal is gone, who reaches the API, the tunnel to a PBX that this machine's own
# sshd plays, and a copy of the whole hub on a Mac that it plays too, with a new hub made from it.
#
#   docker build -t pos-backend:local backend && sudo infra/hub/ci/hub-check.sh
#
# It lays a hub out in /opt/pos and changes the machine around it (systemd units, iptables, a key in the
# caller's authorized_keys). NEVER on a hub: it refuses when /opt/pos is one already.
#
# On a developer's machine that lacks something a part needs (systemd, sshd, the real face models),
# POS_HUB_CHECK_PARTIAL=1 skips that part and says so; without it a missing part fails. POS_SYSROOT puts
# the hub's own files under another folder, as the tests of backend/tests/hub do.
set -euo pipefail

root=${POS_SYSROOT:-}
partial=${POS_HUB_CHECK_PARTIAL:-}
src=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
hub=$root/opt/pos
backups=$root/var/backups/pos

hubctl() { "$root/usr/local/bin/hubctl" "$@"; }
compose() { docker compose --project-directory "$hub" -f "$hub/src/infra/hub/docker-compose.yml" "$@"; }
step() { printf '\n==> %s\n' "$*"; }
fail() {
  printf '\nFAILED: %s\n' "$*" >&2
  compose ps >&2 || true
  compose logs --tail 40 >&2 || true
  # the hub's own files as they stand: whose they are and who may read them (names and modes, nothing of theirs)
  ls -lan "$hub" "$hub"/pbx "$backups" >&2 2> /dev/null || true
  exit 1
}
is() { # $1: a file, $2: its mode and its owner's number, as `stat -c '%a %u'` says them
  [[ "$(stat -c '%a %u' "$1")" == "$2" ]] || fail "$1 is $(stat -c '%a, owned by %u' "$1"); it should be $2"
}
skip() {
  [[ -n "$partial" ]] || fail "$1 (POS_HUB_CHECK_PARTIAL=1 skips this part on a machine that cannot run it)"
  echo "(skipped: $1)"
}
up() {
  for _ in $(seq 1 90); do
    if curl -fsS http://127.0.0.1:8000/health > /dev/null 2>&1; then return 0; fi
    sleep 1
  done
  return 1
}
sql() { compose exec -T db psql -U pos -d pos -Atq -c "$1"; }
notes() { sql 'SELECT count(*) FROM before_the_update'; }
reach() { # $1: the service that asks, $2 $3: the service and port it asks for
  compose exec -T "$1" python -c \
    'import socket, sys; socket.create_connection((sys.argv[1], int(sys.argv[2])), 3)' "$2" "$3" 2> /dev/null
}

sshd_here() { # this machine's own sshd, which plays another computer: sets who signs in there, where, and their keys
  who=${SUDO_USER:-root}
  where=$(hostname -I | awk '{print $1}')
  keys=$(getent passwd "$who" | cut -d: -f6)/.ssh
  if ! ss -ltn 2> /dev/null | grep -q ':22 '; then
    mkdir -p /run/sshd
    ssh-keygen -A > /dev/null
    "$(command -v sshd)"
  fi
  install -d -m 0700 -o "$who" "$keys"
  touch "$keys/authorized_keys"
  chown "$who" "$keys/authorized_keys"
  chmod 0600 "$keys/authorized_keys"
}

[[ $EUID -eq 0 ]] || fail "run as root (sudo)"
[[ ! -e "$hub/.env" ]] || fail "$hub is a hub already: this is for a throwaway machine"
docker image inspect pos-backend:local > /dev/null 2>&1 || fail "build the image first: docker build -t pos-backend:local backend"

step "A database as a hub had it before this layout: made by the compose file as it was"
install -d -m 0750 "$hub"
(
  umask 077
  printf 'POSTGRES_PASSWORD=%s\nPOS_NODE=pos-hub1\n' "$(openssl rand -hex 12)" > "$hub/.env"
  # What this machine makes of the umask where the hub lives. A folder with a default ACL (setfacl -d) hands
  # its own modes to every new file, whatever the umask: the hub's secrets say their modes themselves, and the
  # steps below look at them, so the check holds on such a machine too.
  : > "$hub/.made-under-umask-077"
)
made=$(stat -c %a "$hub/.made-under-umask-077")
rm -f "$hub/.made-under-umask-077"
if [[ "$made" == 600 ]]; then
  echo "this machine heeds the umask in $hub (a file made under 077 is 600)"
else
  echo "this machine does NOT heed the umask in $hub: a file made under 077 is $made (a default ACL: $(ls -ld "$hub"))"
fi
chmod 0600 "$hub/.env" # as bootstrap.sh does
ln -sfn "$src" "$hub/src"
was=$(mktemp -d)
cat > "$was/docker-compose.yml" << 'WAS'
services:
  db:
    image: postgres:16-alpine
    environment:
      POSTGRES_DB: pos
      POSTGRES_USER: pos
      POSTGRES_PASSWORD: ${POSTGRES_PASSWORD:?}
    volumes:
      - pos-db:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U pos -d pos"]
      interval: 2s
      timeout: 3s
      retries: 30
volumes:
  pos-db:
WAS
earlier() { docker compose --project-directory "$hub" -f "$was/docker-compose.yml" "$@"; }
earlier up -d --wait db
earlier exec -T db psql -U pos -d pos -q \
  -c "CREATE TABLE before_the_update (note text)" -c "INSERT INTO before_the_update VALUES ('kept')"
earlier down # the services go and the volume stays, as an update leaves it
rm -rf "$was"

step "The hub's services, laid out as bootstrap.sh lays them out, on that database"
install -d "$root/usr/local/bin"
install -m 0755 "$src/infra/hub/hubctl" "$root/usr/local/bin/hubctl"
(
  # shellcheck disable=SC1091
  source "$src/infra/hub/bootstrap.sh"
  hub_folders
)
compose up -d
up || fail "the API did not come up"
[[ "$(sql 'SELECT note FROM before_the_update')" == kept ]] || fail "the database from before is not read"

step "The hub brought that database under its migrations as it started, and says which one it has"
# (docs/migrations.md: the tables are made by numbered steps, written down in schema_migrations as they are applied)
[[ "$(sql 'SELECT max(version) FROM schema_migrations' || true)" -ge 1 ]] || fail "the hub did not bring its database up to date"
curl -fsS http://127.0.0.1:8000/health | jq -e '.schema >= 1' > /dev/null || fail "the API does not say which migration its database has"
listed=$(compose exec -T api python -m pos.migrations) || fail "python -m pos.migrations did not run in the API's container"
echo "$listed"
grep -q '^001 baseline: applied ' <<< "$listed" || fail "the first migration is not listed as applied"

step "Every service is held in: no root, no capabilities, nothing written to its own files, limits, logs that end"
for service in db api door tunnel; do
  held=$(docker inspect "$(compose ps -q "$service")" | jq '.[0].HostConfig | {
    ReadonlyRootfs, CapDrop, SecurityOpt, Memory, PidsLimit, logs: .LogConfig}')
  jq -e '.ReadonlyRootfs and .CapDrop == ["ALL"] and (.SecurityOpt | index("no-new-privileges:true") != null)
    and .Memory > 0 and .PidsLimit > 0
    and .logs.Type == "json-file" and .logs.Config["max-size"] == "20m" and .logs.Config["max-file"] == "5"' \
    <<< "$held" > /dev/null || fail "$service is not held in: $held"
  [[ "$(compose exec -T "$service" id -u)" != 0 ]] || fail "$service runs as root"
  compose exec -T "$service" sh -c '! touch /written-by-the-check 2> /dev/null' || fail "$service can write its own files"
  echo "$service: held in"
done

step "The API's port is open on IPv4 and on nothing else: the rules that say who reaches it are IPv4 rules"
# (Docker's own word of where it opened the port, and then a call to the hub over IPv6, which nothing answers.
# Published as "8000:8000" it was open on [::] as well on CI's runner.)
opened=$(docker inspect -f '{{range .NetworkSettings.Ports}}{{range .}}{{.HostIp}} {{end}}{{end}}' "$(compose ps -q api)")
# Two ports: plain http on 8000 and https on 8443 (docs/tls.md), each on IPv4 alone.
[[ "$opened" == "0.0.0.0 0.0.0.0 " ]] || fail "the API's ports are opened on: $opened"
if curl -fsS -g -m 3 -o /dev/null 'http://[::1]:8000/health' 2> /dev/null; then fail "the API answers on IPv6"; fi
if curl -fsS -g -k -m 3 -o /dev/null 'https://[::1]:8443/health' 2> /dev/null; then fail "the API answers https on IPv6"; fi
echo "IPv4 only"

step "The API answers https under the location's authority, and a screen that trusts it alone gets in"
told=$(curl -fsS -m 5 http://127.0.0.1:8000/screens/tls 2> /dev/null || true)
if [[ -z "$told" ]]; then
  skip "this hub serves no https (no secret to make its authority from)"
else
  authority=$(mktemp)
  jq -r .ca <<< "$told" > "$authority"
  curl -fsS -m 5 --cacert "$authority" https://127.0.0.1:8443/health | jq -e '.status == "ok"' > /dev/null \
    || fail "the API does not answer https under the authority it tells the screens"
  curl -fsS -m 5 --cacert "$authority" https://localhost:8443/screens/me | jq -e '.encrypted == true' > /dev/null \
    || fail "a call over https is not said to be one"
  if curl -fsS -m 5 -o /dev/null https://127.0.0.1:8443/health 2> /dev/null; then
    fail "the system's own authorities vouch for the hub's certificate"
  fi
  rm -f "$authority"
  echo "https on 8443, $(jq -r '.fingerprint[0:23]' <<< "$told")..."
fi

step "The services are kept apart: the door (which the internet reaches) sees the API and nothing behind it"
reach api db 5432 || fail "the API does not reach its database"
reach door api 8000 || fail "the door does not reach the API"
reach tunnel door 8090 || fail "the tunnel does not reach the door"
if reach door db 5432; then fail "the door reaches the database"; fi
if reach tunnel api 8000; then fail "the tunnel reaches the API"; fi
if reach tunnel db 5432; then fail "the tunnel reaches the database"; fi
echo "apart"

step "The face models, run for real inside the image"
# shellcheck disable=SC2016  # the container's own shell works that out
if compose exec -T api sh -c 'test "$(stat -c %s /app/models/w600k_r50.onnx 2> /dev/null || echo 0)" -gt 1000000'; then
  compose exec -T api python - < "$src/infra/hub/ci/onnx-check.py" || fail "the face models did not run"
else
  skip "this image has no face models"
fi

step "What a text carries, made playable inside the API as it is held in (ffmpeg and poppler, for real)"
if compose exec -T api sh -c 'command -v ffmpeg > /dev/null && command -v pdftoppm > /dev/null'; then
  compose exec -T api python - < "$src/infra/hub/ci/text-media-check.py" || fail "the API, held in, could not make a text's file playable"
else
  skip "this image has no ffmpeg or poppler"
fi

step "What a restart keeps: migration 3's tables, and an event photo (its row in the database, its picture a file)"
# (docs/migrations.md, "Migration 3"; docs/hub-operations.md, "Event photos": the pictures are files in the
# hub's photos folder, which is the API's own user's and is mounted into the API as it is held in)
grep -q '^003 failover stores: applied ' <<< "$listed" || fail "migration 3 is not listed as applied"
for table in print_job event_photo order_number; do
  [[ "$(sql "SELECT to_regclass('public.$table') IS NOT NULL")" == t ]] || fail "the database has no table $table"
done
is "$hub/photos" "700 10001"
# /9j/2Q== is the least a JPEG can be (its first and its last two bytes): the hub looks at how a picture starts
curl -fsS -X POST http://127.0.0.1:8000/events/photos -H 'content-type: application/json' \
  -d '{"photo_id": "hub-check-1", "device": "hub-check", "event": "void", "jpeg_b64": "/9j/2Q=="}' > /dev/null \
  || fail "the API did not keep an event photo"
picture=$(sql "SELECT file FROM event_photo WHERE photo_id = 'hub-check-1'")
[[ -n "$picture" && -s "$hub/photos/$picture" ]] || fail "the photo's picture is no file in $hub/photos (its row names '$picture')"
is "$hub/photos/$picture" "600 10001"
compose restart api
up || fail "the API did not come up again"
[[ "$(sql "SELECT count(*) FROM event_photo WHERE photo_id = 'hub-check-1'")" == 1 && -s "$hub/photos/$picture" ]] \
  || fail "a restart lost the event photo"
compose exec -T api python -c '
import sys
from pos.identity.photos import default_photos
photos = default_photos()
photo = photos.get("hub-check-1")
photos.close()
sys.exit(0 if photo is not None and photo.jpeg == b"\xff\xd8\xff\xd9" else 1)' \
  || fail "the API that started again does not read the picture back"
echo "kept: $hub/photos/$picture"

step "hubctl: a backup, the database put back from it, and that undone"
hubctl backup
file=$(find "$backups" -name 'pos-*.sql.gz' | sort | tail -n 1)
[[ "$(stat -c %a "$backups")" == 700 && "$(stat -c %a "$file")" == 600 ]] || fail "a backup is not root's alone"
gzip -dc "$file" | grep -c before_the_update > /dev/null || fail "the backup does not hold the database"
sql "INSERT INTO before_the_update VALUES ('written after the backup')"
hubctl restore latest --yes
up || fail "the API did not come up on the database put back"
[[ "$(notes)" == 1 ]] || fail "the backup was not put back: $(notes) notes"
hubctl restore undo --yes
up || fail "the API did not come up after the undo"
[[ "$(notes)" == 2 ]] || fail "the undo did not bring back what was there: $(notes) notes"
hubctl backup list
said=$(hubctl status) || fail "hubctl status failed"
echo "$said"
grep -Eq '^schema: [0-9]+ \(' <<< "$said" || fail "hubctl status does not say which migration the database has"
grep -Eq '^photos: 1 kept in ' <<< "$said" || fail "hubctl status does not say how many event photos the hub keeps"

step "A backup tried out: put into a database of its own, read, and taken away again; and one that is broken inside"
hubctl backup try || fail "the newest backup could not be read back"
grep -q ' ok$' "$backups/tried" || fail "it is not written down that the backup was tried out"
broken=$backups/pos-19990101-000000.sql.gz
gzip -dc "$file" | sed 's/^CREATE TABLE public.before_the_update/CREATE TABEL public.before_the_update/' | gzip > "$broken"
if hubctl backup try "$(basename "$broken")" > /dev/null 2>&1; then fail "a broken backup was taken for a good one"; fi
grep -q ' failed$' "$backups/tried" || fail "it is not written down that the backup could not be read back"
rm -f "$broken" "$backups/tried"
[[ -z "$(sql "SELECT 1 FROM pg_database WHERE datname = 'pos_try'")" ]] || fail "the database of the try was left behind"
[[ "$(notes)" == 2 ]] || fail "trying a backup out changed the hub's own database"

step "A machine that was left on UTC, as Ubuntu Server is installed, is put on the restaurant's time"
if [[ -z "$root" && -d /run/systemd/system ]]; then
  timedatectl set-timezone Etc/UTC
  hubctl backup
  last=$(find "$backups" -name 'pos-*.sql.gz' -printf '%T@ %p\n' | sort -n | tail -n 1 | cut -d ' ' -f 2-)
  sum=$(sha256sum < "$last")
  hubctl watch time | grep "keeps the restaurant's time from now on (America/New_York)" || fail "the machine is still on UTC"
  [[ "$(date +%Z)" == E?T ]] || fail "the machine's clock says $(date)"
  hubctl status 2> /dev/null | grep -E '^time: [0-9:]{5} E[SD]T; ' || fail "hubctl status does not say the restaurant's time"
  last=$(find "$backups" -name 'pos-*.sql.gz' | LC_ALL=C sort | tail -n 1)
  [[ "$(sha256sum < "$last")" == "$sum" ]] || fail "the newest backup is not the first of the list any more"
  [[ "$(basename "$last")" == pos-$(date -r "$last" +%Y%m%d)-* ]] || fail "a backup of $(date -r "$last") is named $(basename "$last")"
  [[ -z "$(hubctl watch time)" ]] || fail "asked a second time, the machine's clock was set again"
else
  skip "no systemd here"
fi

step "A backup every night: the timer, and the unit it starts"
if [[ -z "$root" && -d /run/systemd/system ]]; then
  hubctl backup nightly on
  hubctl backup nightly on > /dev/null || fail "asked a second time, with its units there already, the nightly backup stopped"
  systemctl is-enabled --quiet pos-backup.timer || fail "the timer is not on"
  had=$(find "$backups" -name 'pos-*.sql.gz' | wc -l)
  systemctl start pos-backup.service || fail "the nightly unit failed: $(journalctl -u pos-backup -n 20 --no-pager)"
  [[ "$(find "$backups" -name 'pos-*.sql.gz' | wc -l)" -gt "$had" ]] || fail "the nightly unit made no backup"
  grep -q ' ok$' "$backups/tried" || fail "the nightly unit did not try its backup out: $(journalctl -u pos-backup -n 20 --no-pager)"
  hubctl backup nightly status
  hubctl backup nightly off
else
  skip "no systemd here"
fi

step "The night's backup on a machine that has just started: Docker is up before the database is, and it waits"
compose stop api db > /dev/null 2>&1
if hubctl backup > /dev/null 2>&1; then fail "a backup was made of a database that is down"; fi
had=$(find "$backups" -name 'pos-*.sql.gz' | wc -l)
(sleep 5 && compose start db > /dev/null 2>&1) & # the database comes up a little later, as after a start
POS_DB_WAIT=120 hubctl backup || fail "the backup did not wait for the database to come up"
wait
[[ "$(find "$backups" -name 'pos-*.sql.gz' | wc -l)" -gt "$had" ]] || fail "after the wait there is no backup"
compose up -d
up || fail "the API did not come up again"
echo "waited, and backed up"

step "The watch: an API that was left stopped is started again after three minutes, and it is written down"
compose stop api > /dev/null 2>&1
hubctl watch run
hubctl watch run
if curl -fsS -m 3 -o /dev/null http://127.0.0.1:8000/health 2> /dev/null; then fail "the API was started before three minutes were over"; fi
said=$(hubctl status 2> /dev/null) || fail "hubctl status failed on a hub that is down"
grep -A 4 '^api:' <<< "$said"
grep -q 'down: the API stopped (exit code' <<< "$said" || fail "hubctl status does not say why the API is down"
hubctl watch run
up || fail "the watch did not start the API again: $(cat "$hub/watch.log")"
hubctl watch run
hubctl watch status
grep -q 'has not answered for 3 minutes: the API stopped (exit code' "$hub/watch.log" || fail "what the watch did is not written down"
grep -q 'answers again, after 3 minutes' "$hub/watch.log" || fail "that the hub answers again is not written down"
# and what a manager's app is told of it (docs/hub-operations.md, "What a manager sees of it in the app"): the API
# reads the watch's note as it is held in, and tells it to nobody who is not signed in
note=$(compose exec -T api python -c 'import json, os, time
from pos.api.machine import machine_now
print(json.dumps(machine_now(os.environ.get("POS_MACHINE_DIR"), time.time())))') || fail "the API cannot read its machine's note"
jq . <<< "$note"
jq -e '.known and .watched and .disk_used > 0 and .backup_ms > 0 and .again[0].why == "stopped" and .again[0].away_min == 3' \
  <<< "$note" > /dev/null || fail "the watch's note does not say how the machine is"
if compose exec -T api sh -c ': > /machine/state.json' 2> /dev/null; then fail "the API can write its machine's note"; fi
code=$(curl -sS -m 5 -o /dev/null -w '%{http_code}' http://127.0.0.1:8000/hub/machine)
[[ "$code" == 401 ]] || fail "how the machine is was told to somebody not signed in ($code)"
if [[ -z "$root" && -d /run/systemd/system ]]; then
  hubctl watch on
  hubctl watch on > /dev/null || fail "asked a second time, with its units there already, the watch stopped"
  systemctl is-enabled --quiet pos-watch.timer || fail "the watch's timer is not on"
  systemctl start pos-watch.service || fail "the watch's unit failed: $(journalctl -u pos-watch -n 20 --no-pager)"
  hubctl watch off
  if systemctl is-enabled --quiet pos-watch.timer 2> /dev/null; then fail "the watch's timer is still on"; fi
else
  skip "no systemd here, so no timer"
fi

step "A way back goes on when its terminal is gone, as an update and a restore do"
if [[ -z "$root" && -d /run/systemd/system ]]; then
  docker tag pos-backend:local pos-backend:previous
  compose stop api > /dev/null 2>&1 # so that it has something to wait for
  setsid "$root/usr/local/bin/hubctl" rollback > /dev/null 2>&1 &
  terminal=$!
  for _ in $(seq 1 100); do
    if systemctl is-active --quiet pos-hubctl.service; then break; fi
    sleep 0.1
  done
  systemctl is-active --quiet pos-hubctl.service || fail "the way back does not run as a service of its own"
  kill -HUP -- "-$terminal" # what a closed laptop sends
  wait "$terminal" 2> /dev/null || true
  for _ in $(seq 1 120); do
    if [[ -s "$hub/hubctl.ended" ]]; then break; fi
    sleep 1
  done
  cat "$hub/hubctl.log"
  [[ "$(cat "$hub/hubctl.ended" 2> /dev/null)" == 0 ]] || fail "the way back did not end well without its terminal"
  up || fail "the API did not come up"
  hubctl status 2> /dev/null | grep '^last: hubctl rollback ended well' || fail "hubctl status does not say how the last one ended"
else
  skip "no systemd here"
fi

step "Who reaches the API: hubctl firewall, between machines beside the hub"
if command -v ip > /dev/null && ip netns list > /dev/null 2>&1; then
  bash "$src/infra/hub/ci/firewall-check.sh" "$root/usr/local/bin/hubctl"
else
  skip "no network namespaces here"
fi

step "The tunnel to the PBX: this machine's sshd plays the PBX, with a manager interface of the tests' behind it"
if [[ -z "$root" ]] && command -v sshd > /dev/null \
  && docker run --rm --entrypoint sh pos-backend:local -c 'command -v ssh' > /dev/null 2>&1; then
  sshd_here
  # A secret as FreePBX may make one: the hub's file must hand it to the API as it is (before, a $ in it was
  # read by Compose as the start of a variable, and the API signed in with another secret).
  # shellcheck disable=SC2016  # the $ is the point
  secret='ci $ecret "quoted" \ and # more'
  docker rm -f pos-check-pbx > /dev/null 2>&1 || true
  docker run -d --name pos-check-pbx --network host -v "$src/backend/tests:/tests:ro" -e SECRET="$secret" \
    --entrypoint python pos-backend:local -c '
import asyncio, os, sys
sys.path.insert(0, "/tests")
from phones.fake_ami import FakePBX

async def main():
    pbx = FakePBX(secret=os.environ["SECRET"])
    server = await asyncio.start_server(pbx._serve, "127.0.0.1", 5038)
    async with server:
        await server.serve_forever()

asyncio.run(main())' > /dev/null
  hubctl pbx key | grep '^restrict,' >> "$keys/authorized_keys"
  is "$hub/pbx/id_ed25519" "600 10001" # the tunnel's own and nobody else's: ssh in the tunnel takes no other
  printf '%s\n' "$secret" | hubctl pbx link "$who@$where" || fail "hubctl pbx link did not link"
  [[ "$(compose exec -T api printenv POS_AMI_SECRET)" == "$secret" ]] || fail "the API did not get the secret as it was typed"
  is "$hub/.env" "600 0" # where hubctl has just written the secret
  curl -fsS http://127.0.0.1:8000/phones/status | jq -e '.connected == true' > /dev/null \
    || fail "the hub does not reach the manager interface through the tunnel"
  compose exec -T pbx sh -c '! touch /pbx/written-by-the-check 2> /dev/null' || fail "the tunnel can write beside its key"
  echo "linked: the tunnel is up with its key read-only and the PBX's host key on file"

  # Another machine at the PBX's address: the tunnel must not open to it.
  cp -p "$hub/pbx/known_hosts" "$hub/pbx/known_hosts.was"
  other=$(mktemp -d)
  ssh-keygen -q -t ed25519 -N '' -f "$other/key"
  printf '%s %s\n' "$where" "$(cut -d' ' -f1,2 "$other/key.pub")" > "$hub/pbx/known_hosts"
  compose up -d --force-recreate pbx
  refused=""
  for _ in $(seq 1 30); do
    if compose logs pbx 2>&1 | grep -Eq 'Host key verification failed|IDENTIFICATION HAS CHANGED'; then
      refused=yes
      break
    fi
    sleep 1
  done
  [[ -n "$refused" ]] || fail "the tunnel opened to a machine that showed another host key"
  mv -f "$hub/pbx/known_hosts.was" "$hub/pbx/known_hosts"
  rm -rf "$other"
  docker rm -f pos-check-pbx > /dev/null
  echo "refused: a machine with another host key gets no tunnel"
else
  skip "no sshd here, or an image without ssh"
fi

step "A copy of the whole hub on another computer: this machine's sshd plays the Mac"
if [[ -z "$root" && -d /run/systemd/system ]] && command -v sshd > /dev/null; then
  sshd_here
  folder=$(dirname "$keys")/POS\ copies
  copy_there() { find "$folder" -name 'pos-hub1-*.age' | sort | tail -n 1; }
  # What a person types there is a password. Here it is a key of root's own.
  install -d -m 0700 /root/.ssh
  [[ -f /root/.ssh/id_ed25519 ]] || ssh-keygen -q -t ed25519 -N '' -f /root/.ssh/id_ed25519
  cat /root/.ssh/id_ed25519.pub >> "$keys/authorized_keys"
  hubctl copies to "$who@$where" < /dev/null || fail "the hub did not send a copy of itself"
  key=$(tr -d '-' < "$hub/copies/key" | tr '[:upper:]' '[:lower:]') # as somebody types it from the paper
  printf '\n%s\n' "$key" | hubctl copies key | grep -qx 'That is the key.' || fail "the key that was typed is not taken"
  copy=$(copy_there)
  [[ -s "$copy" ]] || fail "there is no copy in $folder"
  is "$copy" "600 $(id -u "$who")"
  if grep -aq before_the_update "$copy"; then fail "a copy can be read without its key"; fi
  as_the_hub() {
    ssh -i "$hub/copies/id_ed25519" -o IdentitiesOnly=yes -o BatchMode=yes -o UserKnownHostsFile="$hub/copies/known_hosts" \
      "$who@$where" "$@"
  }
  as_the_hub list | grep -q "^${copy##*/} " || fail "the hub's key does not list its copies"
  if as_the_hub get newest > /dev/null 2>&1; then fail "the hub's key reads a copy back"; fi
  if as_the_hub cat /etc/hostname > /dev/null 2>&1; then fail "the hub's key runs something else on that computer"; fi
  systemctl is-enabled --quiet pos-copies.timer || fail "the copies' timer is not on"
  systemctl start pos-copies.service || fail "the copies' unit failed: $(journalctl -u pos-copies -n 20 --no-pager)"
  [[ "$(copy_there)" != "$copy" ]] || fail "the copies' unit sent no copy: $(hubctl copies)"
  hubctl copies
  if hubctl copies | grep '^ *=>'; then fail "hubctl copies says that something is wrong"; fi

  step "The hub and its disk are gone: a new one, made with bootstrap.sh's folders, becomes it again from the copy"
  hub_keys() { compose exec -T api sh -c 'find /keys -type f -exec sha256sum {} +' | sort; }
  [[ "$(notes)" == 2 ]] || fail "the hub does not hold what it held: $(notes) notes"
  had=$(hub_keys)
  [[ -n "$had" ]] || fail "the hub has no keys to compare"
  compose down -v
  rm -rf "$hub"
  install -d -m 0750 "$hub"
  (umask 077 && printf 'POSTGRES_PASSWORD=%s\nPOS_NODE=pos-hub1\n' "$(openssl rand -hex 12)" > "$hub/.env")
  chmod 0600 "$hub/.env"
  cp -p "$hub/.env" "$hub.new-env"
  ln -sfn "$src" "$hub/src"
  (
    # shellcheck disable=SC1091
    source "$src/infra/hub/bootstrap.sh"
    hub_folders
  )
  compose up -d
  up || fail "the new computer's hub did not come up"
  [[ "$(hub_keys)" != "$had" ]] || fail "the new hub has the old one's keys already"
  if printf 'POSC-0000\n' | hubctl copies back "$who@$where"; then fail "a copy was opened with a wrong key"; fi
  [[ -z "$(sql "SELECT to_regclass('public.before_the_update')")" ]] || fail "a wrong key changed the new hub"
  printf '%s\ny\n' "$key" | hubctl copies back "$who@$where" || fail "the new computer did not become the hub"
  up || fail "the API did not come up on the copy"
  [[ "$(notes)" == 2 ]] || fail "the copy was not put in: $(notes) notes"
  [[ "$(hub_keys)" == "$had" ]] || fail "the new computer has not the hub's keys"
  is "$hub/.env" "600 0"
  grep -qxF "$(grep '^POSTGRES_PASSWORD=' "$hub.new-env")" "$hub/.env" || fail "the new computer lost its own database's password"
  if [[ -n "$(sed -n 's/^POS_PBX_SSH=//p' "$hub/.env")" ]]; then # (as the part above linked it)
    is "$hub/pbx/id_ed25519" "600 10001"
    [[ -n "$(compose ps -q pbx)" ]] || fail "the new hub does not keep the tunnel to the PBX"
  fi
  hubctl copies now || fail "the new hub does not send its own copies"
  [[ -s "$copy" || -s "$(copy_there)" ]] || fail "the old hub's copy is gone from $folder"
  find "$folder" -name 'pos-hub1_2-*.age' | grep -q . || fail "the new hub's copies do not go by a name of their own"
  echo "the same hub, on a new computer"

  step "And that undone: the new computer is what it was before"
  hubctl restore undo --yes
  up || fail "the API did not come up after the undo"
  [[ -z "$(sql "SELECT to_regclass('public.before_the_update')")" ]] || fail "the undo left the other hub's database"
  [[ "$(hub_keys)" != "$had" ]] || fail "the undo left the other hub's keys"
  cmp -s "$hub/.env" "$hub.new-env" || fail "the undo did not bring the new computer's own secrets back"
  [[ ! -s "$hub/copies/to" ]] || fail "the undo left the other hub's copies on"
  rm -f "$hub.new-env"
else
  skip "no sshd or no systemd here"
fi

step "Done"
compose ps
compose down -v
echo "The hub's checks passed."
