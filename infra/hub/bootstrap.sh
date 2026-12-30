#!/usr/bin/env bash
# Turn a fresh Ubuntu (22.04 or newer) or Debian (12 or newer) mini PC into a POS hub.
#
#   sudo ./infra/hub/bootstrap.sh --name pos-hub1 [--lan 192.168.10.0/24] [--ssh-from 192.168.10.0/24]
#
# Run it from a clone of the repository. It is safe to run again: every step only does what is missing.
set -euo pipefail

# Where the machine's files are: nothing on a hub. The tests give the script a folder of its own
# (backend/tests/hub), and read this file in as a library: everything down to "Read in as a library" only
# defines what the run below it uses.
POS_SYSROOT="${POS_SYSROOT:-}"
HUB_NAME="pos-hub1"
LAN=""
SSH_FROM=""
ADMIN="${SUDO_USER:-}"
OWNER="Owner"
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
POS_HOME="$POS_SYSROOT/opt/pos"
REBOOT_AT=""
KEEP_SSH_PASSWORDS=""

usage() {
  sed -n '2,6p' "$0"
  echo "  --name NAME        hostname of this hub (pos-hub1): lowercase letters, digits and hyphens"
  echo "  --lan CIDR         the POS network; detected from the default route when omitted"
  echo "  --ssh-from CIDR    where SSH may come from; the LAN when omitted"
  echo "  --admin USER       user added to the docker group; the sudo caller when omitted"
  echo "  --owner NAME       a new hub's first person, its owner (Owner). The PIN is asked for; with no terminal"
  echo "                     to ask at, one is made and shown once at the end"
  echo "  --src DIR          the repository clone to deploy; this script's own clone when omitted"
  echo "  --reboot-at HH:MM  when the hub restarts for a security update that needs it, or never. Left out, the"
  echo "                     hub's number says: pos-hub1 04:30, pos-hub2 04:50, and so on, so that the two hubs of"
  echo "                     a location are never down together"
  echo "  --keep-ssh-passwords  SSH goes on taking passwords even when the admin has a key on the hub"
  exit "${1:-0}"
}

log() { printf '\n==> %s\n' "$*"; }
die() { echo "error: $*" >&2; exit 1; }

# A hub's name is its hostname, its name among the location's hubs, and a word in two files this script
# rewrites with sed (/etc/hosts and the hub's own): one lowercase label as a network takes it, and nothing
# else. Before, a `/` or an `&` in it rewrote those lines into something else.
valid_name() { [[ "$1" =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ ]]; }

valid_time() { [[ "$1" == never || "$1" =~ ^([01][0-9]|2[0-3]):[0-5][0-9]$ ]]; }

# What was typed for a network, as the network it names (172.19.1.179/24 is 172.19.1.0/24); fails on anything
# else. It goes into the firewall's rules and into the clock's settings, a file root writes. 0.0.0.0/0 is
# anything else too: every address there is, which is no network of a restaurant's own, and SSH, the API's
# port and the clock would be open to all of them.
net_of() {
  python3 -c '
import ipaddress, sys
net = ipaddress.ip_network(sys.argv[1], strict=False)
if net.version != 4 or net.prefixlen == 0:
    sys.exit(1)
print(net)' "$1" 2> /dev/null
}

# When this hub restarts for an update that needs it. Before, every hub did at 04:30: the two hubs of a
# location in the same minute, and the location with them. A location's hubs are numbered (pos-hub1,
# pos-hub2): each number has a time of its own, 20 minutes after the one before (04:30, 04:50, 05:10, 05:30,
# then over again). A name without a number: 04:30.
reboot_time() {
  local n=1 minutes
  if [[ "$1" =~ ([0-9]{1,2})$ ]]; then
    n=$((10#${BASH_REMATCH[1]}))
  fi
  minutes=$((4 * 60 + 30 + 20 * ((n + 3) % 4)))
  printf '%02d:%02d\n' $((minutes / 60)) $((minutes % 60))
}

updates_restart() { # $1: HH:MM, or never
  local conf="$POS_SYSROOT/etc/apt/apt.conf.d/52pos-hub"
  if [[ "$1" == never ]]; then
    cat > "$conf" << APT
Unattended-Upgrade::Automatic-Reboot "false";
Unattended-Upgrade::Remove-Unused-Dependencies "true";
APT
  else
    cat > "$conf" << APT
Unattended-Upgrade::Automatic-Reboot "true";
Unattended-Upgrade::Automatic-Reboot-Time "$1";
Unattended-Upgrade::Remove-Unused-Dependencies "true";
APT
  fi
}

# The hub's own firewall (ufw): SSH from one network; the API, the clock and discovery from the POS network.
# Rules are only ever added. Before, every run began with `ufw --force reset`: on a hub in use that threw away
# whatever its owner had added since (a VPN, another way in for SSH), and could shut them out in the middle of
# the run. "Nothing in, everything out" is set only where no firewall is on yet.
# Docker publishes the API's port past ufw, so the rule for port 8000 here covers little: who reaches the API is
# hubctl firewall's to say (docs/hub-operations.md, "Who reaches the hub").
firewall() { # $1: the POS network, $2: where SSH may come from
  local on=""
  if [[ "$(ufw status 2> /dev/null)" == *"Status: active"* ]]; then
    on=1
  else
    ufw default deny incoming > /dev/null
    ufw default allow outgoing > /dev/null
  fi
  ufw allow from "$2" to any port 22 proto tcp > /dev/null
  ufw allow from "$1" to any port 8000 proto tcp > /dev/null
  ufw allow from "$1" to any port 8443 proto tcp > /dev/null
  ufw allow from "$1" to any port 123 proto udp > /dev/null
  ufw allow from "$1" to any port 5353 proto udp > /dev/null
  [[ -n "$on" ]] || ufw --force enable > /dev/null
}

# What comes in on stdin, as a file of the mode named: written beside it and renamed into place. (Not
# `install -m 0644 /dev/stdin file`: the install that Ubuntu has from 25.10 on cannot copy what it is handed on
# a pipe over a file that is there, and this script, run again on a hub in use, stopped at the first such file.)
put() { # MODE FILE
  local tmp
  tmp=$(mktemp "$2.XXXXXX")
  if cat > "$tmp" && chmod "$1" "$tmp" && mv -f "$tmp" "$2"; then return 0; fi
  rm -f "$tmp"
  return 1
}

# Whether a file of keys, as sshd reads one (authorized_keys), holds a key that opens a shell: a line that is
# no note, names a kind of key and carries one, and is not tied to one command (`command="..."`: whoever signs
# in with that key gets the command and nothing else). A file with a note in it, or half a pasted line, is no
# way in; before, any file that was not empty counted as one.
has_key() { # $1: the file
  local line kinds='ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp(256|384|521)|sk-ssh-ed25519@openssh\.com|sk-ecdsa-sha2-nistp256@openssh\.com'
  [[ -r "$1" ]] || return 1
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ ! "$line" =~ ^[[:space:]]*(#|$) ]] || continue
    [[ "$line" != *command=* ]] || continue
    if [[ "$line" =~ (^|[[:space:]])($kinds)[[:space:]]+AAAA[A-Za-z0-9+/]{40,}=*([[:space:]]|$) ]]; then return 0; fi
  done < "$1"
  return 1
}

# SSH by key alone, and never as root, once that cannot lock the hub's one admin out: they have a key on the
# hub. The file is the first that sshd reads in its folder, where the first word on a setting is the one kept.
sshd_keys_only() { # $1: the admin
  local conf="$POS_SYSROOT/etc/ssh/sshd_config.d/10-pos-hub.conf" home=""
  if [[ -n "$KEEP_SSH_PASSWORDS" ]]; then
    if [[ -e "$conf" ]]; then
      # An earlier run turned them off: "as asked" is true only once its file is gone and sshd has read that.
      rm -f "$conf"
      systemctl reload ssh 2> /dev/null || true
      echo "SSH takes passwords again on this hub, as asked (an earlier run of this script had turned them off)."
    else
      echo "SSH still takes passwords on this hub, as asked."
    fi
    return 0
  fi
  if [[ -n "$1" && "$1" != root ]]; then
    home=$(getent passwd "$1" 2> /dev/null | cut -d: -f6 || true)
  fi
  if [[ -z "$home" || ! -d "${conf%/*}" ]] || ! has_key "$home/.ssh/authorized_keys"; then
    if [[ -e "$conf" ]]; then
      # Not loosened by itself: the key may be where this script does not look. But said as it is.
      echo "SSH takes no passwords on this hub (an earlier run of this script turned them off), and ${1:-its admin}"
      echo "has no key in ~/.ssh/authorized_keys that opens a shell. Make sure you can still sign in before you leave"
      echo "this terminal; run again with --keep-ssh-passwords, this script turns passwords back on."
    else
      echo "SSH still takes passwords on this hub: ${1:-its admin} has no key on it yet, and with passwords off"
      echo "nobody could sign in. From your own computer: ssh-copy-id ${1:-you}@$HUB_NAME   then run this script again."
    fi
    return 0
  fi
  put 0644 "$conf" << 'SSHD'
# Written by infra/hub/bootstrap.sh: SSH by key alone, never as root.
# To have passwords back: delete this file, then  sudo systemctl reload ssh
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no
SSHD
  if ! sshd -t; then
    rm -f "$conf"
    echo "SSH still takes passwords on this hub: sshd did not take the new setting (above), which was taken back."
    return 0
  fi
  # Nothing to reload where sshd only starts when somebody connects: it reads the file then.
  systemctl reload ssh 2> /dev/null || true
  echo "SSH on this hub takes keys only from now on, and nobody signs in as root ($1 has a key here)."
  echo "A computer that signed in with a password needs a key of its own first: ssh-copy-id from a computer"
  echo "that still gets in, or at the hub's own keyboard: sudo rm ${conf#"$POS_SYSROOT"} && sudo systemctl reload ssh"
}

# Docker's own setting, for every container this hub ever runs: a log is cut off at 20 MB and five are kept.
# (The POS's services say the same for themselves in docker-compose.yml.) Before, a container's log grew until
# the disk was full. What the owner wrote in the file stays; Docker is restarted only when the file changed.
docker_logs_capped() {
  local file="$POS_SYSROOT/etc/docker/daemon.json" was="{}" same now
  [[ ! -s "$file" ]] || was=$(cat "$file")
  if ! same=$(jq -S 'if type == "object" then . else error("not settings") end' <<< "$was" 2> /dev/null); then
    echo "warning: ${file#"$POS_SYSROOT"} cannot be read as Docker's settings: left as it is, with no limit on logs" >&2
    return 0
  fi
  # A size limit is the json-file driver's (and "local"'s) to take: another driver given one stops Docker.
  if ! jq -e '(."log-driver" // "json-file") | IN("json-file", "local")' <<< "$was" > /dev/null; then
    echo "Docker's logs go elsewhere on this hub ($(jq -r '."log-driver"' <<< "$was"), its owner's setting): left as it is."
    return 0
  fi
  now=$(jq -S '{"log-driver": "json-file", "log-opts": {"max-size": "20m", "max-file": "5"}} * .' <<< "$was")
  [[ "$now" != "$same" ]] || return 0
  mkdir -p "${file%/*}"
  printf '%s\n' "$now" > "$file.pos-new"
  chmod 0644 "$file.pos-new"
  mv -f "$file.pos-new" "$file"
  if ! systemctl restart docker; then
    if [[ "$was" == "{}" ]]; then rm -f "$file"; else printf '%s\n' "$was" > "$file"; fi
    systemctl restart docker || true
    echo "warning: Docker did not start with the limit on its logs: the setting was taken back" >&2
  fi
}

# The folders the services read their keys from and the one the API keeps the event photos' pictures in, the
# API's own (uid 10001) and nobody else's, before Docker can make them: a folder Docker makes for a mount is
# root's, and the API could not write its own keys there, nor a picture.
hub_folders() {
  local name
  for name in apns pbx pbx-recordings photos; do
    install -d -m 0700 -o 10001 -g 10001 "$POS_HOME/$name"
  done
}

# The hub says on the POS network that it is one (docs/finding-hubs.md): a service of the kind `_pos-hub._tcp`
# on the API's port, under the machine's own name, with the name the hub goes by (`node`). A screen that is
# being set up looks for that kind and offers what it finds, so nobody types the hub's address. avahi says it:
# the program that already answers for the hub's name (pos-hub1.local). It reads its folder of services again by
# itself when a file there changes. hubctl has the same function, for the update that brings this to a hub in
# use. A hub without avahi is told, and is set up all the same: its address can still be typed.
announced() { # $1: the name the hub goes by
  local dir="$POS_SYSROOT/etc/avahi/services" node=""
  if [[ ! -d "$POS_SYSROOT/etc/avahi" ]]; then
    echo "=> avahi is not on this hub, so the screens do not find it by themselves: its address is typed on each." >&2
    echo "   (sudo apt-get install avahi-daemon, then sudo hubctl update)" >&2
    return 0
  fi
  # the file is XML that root writes: a name goes into it only as a machine's name is spelled
  if valid_name "$1"; then node="    <txt-record>node=$1</txt-record>"; fi
  mkdir -p "$dir"
  put 0644 "$dir/pos-hub.service" << SERVICE
<?xml version="1.0" standalone='no'?>
<!DOCTYPE service-group SYSTEM "avahi-service.dtd">
<!-- Written by the POS hub's own scripts (bootstrap.sh, hubctl update), and written again at every update. -->
<service-group>
  <name replace-wildcards="yes">%h</name>
  <service>
    <type>_pos-hub._tcp</type>
    <port>8000</port>
    <txt-record>v=1</txt-record>
${node}
  </service>
</service-group>
SERVICE
}

# Read in as a library, this is the end of the file.
if [[ "${BASH_SOURCE[0]}" != "$0" ]]; then
  return 0
fi

while [[ $# -gt 0 ]]; do
  case "$1" in
    --name) HUB_NAME="$2"; shift 2 ;;
    --lan) LAN="$2"; shift 2 ;;
    --ssh-from) SSH_FROM="$2"; shift 2 ;;
    --admin) ADMIN="$2"; shift 2 ;;
    --owner) OWNER="$2"; shift 2 ;;
    --src) SRC="$2"; shift 2 ;;
    --reboot-at) REBOOT_AT="$2"; shift 2 ;;
    --keep-ssh-passwords) KEEP_SSH_PASSWORDS=1; shift ;;
    -h | --help) usage ;;
    *) echo "unknown option: $1" >&2; usage 2 ;;
  esac
done

# What was typed is looked at before anything on the machine is changed.
valid_name "$HUB_NAME" \
  || die "--name $HUB_NAME: a hub's name is one word as a network takes it: lowercase letters, digits and hyphens, a letter or a digit first and last, 63 at most (pos-hub1)"
[[ -n "$REBOOT_AT" ]] || REBOOT_AT=$(reboot_time "$HUB_NAME")
valid_time "$REBOOT_AT" || die "--reboot-at $REBOOT_AT: a time of day as 04:30, or never"
if [[ -n "$LAN" ]]; then
  LAN=$(net_of "$LAN") || die "--lan: a network of your own, written as 192.168.10.0/24 (0.0.0.0/0, every address there is, is none)"
fi
if [[ -n "$SSH_FROM" ]]; then
  SSH_FROM=$(net_of "$SSH_FROM") || die "--ssh-from: a network of your own, written as 192.168.10.0/24 (0.0.0.0/0, every address there is, is none)"
fi

[[ $EUID -eq 0 || -n "$POS_SYSROOT" ]] || die "run with sudo"
# shellcheck disable=SC1091
. "$POS_SYSROOT/etc/os-release"
major="${VERSION_ID%%.*}"
case "${ID:-}" in
  ubuntu) [[ ${major:-0} -ge 22 ]] || die "Ubuntu 22.04 or newer needed (this is ${PRETTY_NAME:-unknown})" ;;
  debian) [[ ${major:-0} -ge 12 ]] || die "Debian 12 or newer needed (this is ${PRETTY_NAME:-unknown})" ;;
  *) die "supported: Ubuntu 22.04 or newer, Debian 12 or newer (this is ${PRETTY_NAME:-unknown})" ;;
esac
[[ -f "$SRC/backend/pyproject.toml" ]] || die "no repository at $SRC; run from a clone or pass --src"

if [[ -z "$LAN" ]]; then
  iface=$(ip -o -4 route show default | awk '{print $5; exit}')
  [[ -n "$iface" ]] || die "no default route; connect the wired network first or pass --lan"
  addr=$(ip -o -4 addr show dev "$iface" | awk '{print $4; exit}')
  LAN=$(python3 -c 'import ipaddress, sys; print(ipaddress.ip_interface(sys.argv[1]).network)' "$addr")
fi
SSH_FROM="${SSH_FROM:-$LAN}"
mem_mb=$(awk '/MemTotal/ {print int($2 / 1024)}' /proc/meminfo)
[[ $mem_mb -ge 3500 ]] || echo "warning: ${mem_mb} MB of RAM; 8 GB is the recommended size" >&2

# A new hub's first person is its owner, with a PIN nobody printed anywhere: the demo staff's PINs are in the
# guide and sign nobody in on a hub that is no demo (docs/staff.md, "The demo PINs"). Asked for here, before
# the long steps, so nobody has to wait by the hub for the question. The owner adds everybody else in the app.
guide_pin() { [[ "$1" == 1111 || "$1" == 2222 || "$1" == 3333 || "$1" == 9999 ]]; }
NEW_HUB=""
OWNER_PIN=""
OWNER_PIN_MADE=""
if [[ ! -f "$POS_HOME/.env" ]]; then
  NEW_HUB=1
  # The name goes into one line of the hub's file, among id:name:role:pin entries: plain letters, digits,
  # spaces, dots and hyphens only, so nothing in it reads as a separator, a quote or a comment there. Any
  # other name is typed in the app afterwards (Location, Staff and PINs).
  OWNER=$(printf '%s' "$OWNER" | LC_ALL=C tr -cd 'A-Za-z0-9 .-' | cut -c1-40)
  [[ -n "${OWNER// /}" ]] || OWNER="Owner"
  if [[ -t 0 ]]; then
    while :; do
      read -rsp "A PIN for $OWNER, this hub's owner (four digits; it is not shown as you type): " OWNER_PIN
      echo
      if ! [[ "$OWNER_PIN" =~ ^[0-9]{4}$ ]]; then
        echo "A PIN is four digits."
        continue
      fi
      if guide_pin "$OWNER_PIN"; then
        echo "That PIN is printed in the guide, where anybody can read it. Pick another."
        continue
      fi
      read -rsp "The same PIN once more: " again
      echo
      [[ "$OWNER_PIN" == "$again" ]] && break
      echo "The two are not the same."
    done
    unset again
  else
    while :; do
      OWNER_PIN=$(printf '%04d' $(($(od -An -N4 -tu4 /dev/urandom) % 10000)))
      guide_pin "$OWNER_PIN" || break
    done
    OWNER_PIN_MADE=1
  fi
fi

log "Hostname $HUB_NAME"
hostnamectl set-hostname "$HUB_NAME"
if [[ -d "$POS_SYSROOT/etc/cloud/cloud.cfg.d" ]]; then
  # Ubuntu Server's cloud-init puts the installer's hostname back on every boot unless told not to
  echo "preserve_hostname: true" > "$POS_SYSROOT/etc/cloud/cloud.cfg.d/99-pos-hub.cfg"
fi
if grep -qsE '^127\.0\.1\.1[[:space:]]' "$POS_SYSROOT/etc/hosts"; then
  sed -i -E "s/^127\.0\.1\.1[[:space:]].*/127.0.1.1 $HUB_NAME/" "$POS_SYSROOT/etc/hosts"
else
  echo "127.0.1.1 $HUB_NAME" >> "$POS_SYSROOT/etc/hosts"
fi

log "Packages"
export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -y -q ca-certificates curl gnupg git jq openssl ufw chrony unattended-upgrades \
  avahi-daemon openssh-server lm-sensors

if ! command -v docker > /dev/null; then
  # Docker's own repository when it knows this release; otherwise the distribution's packages, which lag
  # a little but work the same (a brand-new Ubuntu release is not in Docker's repository for a while).
  if curl -fsSIL --max-time 20 "https://download.docker.com/linux/$ID/dists/$VERSION_CODENAME/Release" > /dev/null 2>&1; then
    log "Docker from Docker's repository ($VERSION_CODENAME)"
    install -m 0755 -d "$POS_SYSROOT/etc/apt/keyrings"
    curl -fsSL "https://download.docker.com/linux/$ID/gpg" -o "$POS_SYSROOT/etc/apt/keyrings/docker.asc"
    chmod a+r "$POS_SYSROOT/etc/apt/keyrings/docker.asc"
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] \
https://download.docker.com/linux/$ID $VERSION_CODENAME stable" > "$POS_SYSROOT/etc/apt/sources.list.d/docker.list"
    apt-get update -q
    apt-get install -y -q docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  else
    log "Docker from the $PRETTY_NAME packages (Docker's repository has no $VERSION_CODENAME yet)"
    apt-get install -y -q docker.io docker-buildx docker-compose-v2
  fi
fi
docker_logs_capped
systemctl enable --now docker
docker compose version > /dev/null 2>&1 || die "the docker compose plugin is missing"
if [[ -n "$ADMIN" ]] && id "$ADMIN" > /dev/null 2>&1; then
  usermod -aG docker "$ADMIN"
fi

log "Time: this hub serves the clock to the POS network ($LAN), even without internet"
install -d "$POS_SYSROOT/etc/chrony/conf.d"
cat > "$POS_SYSROOT/etc/chrony/conf.d/pos-hub.conf" << CHRONY
allow $LAN
local stratum 10
CHRONY
systemctl enable --now chrony
systemctl restart chrony

if [[ "$REBOOT_AT" == never ]]; then
  log "Security updates install themselves; this hub never restarts by itself for one (restart it when closed)"
else
  log "Security updates install themselves; a restart, when one is needed, happens at $REBOOT_AT"
fi
install -d "$POS_SYSROOT/etc/apt/apt.conf.d"
cat > "$POS_SYSROOT/etc/apt/apt.conf.d/20auto-upgrades" << APT
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT
updates_restart "$REBOOT_AT"

log "Firewall: SSH from $SSH_FROM; the API, time and discovery from $LAN"
firewall "$LAN" "$SSH_FROM"
announced "$HUB_NAME"
systemctl enable --now avahi-daemon

log "SSH"
sshd_keys_only "$ADMIN"

log "POS services in $POS_HOME"
install -d -m 0750 "$POS_HOME"
if [[ -n "$NEW_HUB" ]]; then
  # POS_SECRET: 256 random bits the hub signs its sign-ins and seals its keys with (docs/security.md, "Keys").
  # A second hub of the same location is given this hub's (infra/hub/FAILOVER.md).
  (
    umask 077
    printf 'POSTGRES_PASSWORD=%s\nPOS_NODE=%s\nPOS_SECRET=%s\nPOS_STAFF=o1:%s:owner:%s\n' \
      "$(openssl rand -hex 24)" "$HUB_NAME" "$(openssl rand -hex 32)" "$OWNER" "$OWNER_PIN" > "$POS_HOME/.env"
  )
fi
sed -i -E "s/^POS_NODE=.*/POS_NODE=$HUB_NAME/" "$POS_HOME/.env"
# Root's alone because it is said, not because of the umask above: where /opt carries a default ACL a new file
# is made as the ACL says, readable by everybody.
chmod 0600 "$POS_HOME/.env"
hub_folders
ln -sfn "$SRC" "$POS_HOME/src"
install -m 0755 "$SRC/infra/hub/hubctl" "$POS_SYSROOT/usr/local/bin/hubctl"
# The hour at which it may restart, and makes the night's backup, is the restaurant's: Ubuntu Server is installed on UTC.
"$POS_SYSROOT/usr/local/bin/hubctl" watch time || true
# The names and addresses the hub's certificate is good for (docs/tls.md): the API makes it as it starts.
"$POS_SYSROOT/usr/local/bin/hubctl" tls names --no-restart > /dev/null || true
# Built with docker build, not compose: the new bake builder refuses a build context behind a symlink
docker build -t pos-backend:local "$SRC/backend"
compose() {
  docker compose --project-directory "$POS_HOME" -f "$POS_HOME/src/infra/hub/docker-compose.yml" "$@"
}
compose up -d --remove-orphans

log "Waiting for the API"
ok=""
for _ in $(seq 1 60); do
  if curl -fsS http://127.0.0.1:8000/health > /dev/null 2>&1; then
    ok=1
    break
  fi
  sleep 2
done
[[ -n "$ok" ]] || { compose ps; compose logs --tail=50 api; die "the API did not come up; see the logs above"; }

if [[ -n "$NEW_HUB" ]]; then
  # A new hub has no screens yet that could be shut out, and nothing a backup could miss: both are on from
  # its first minute. On a hub in use they are its owner's to turn on (the closing lines below say how).
  log "The API answers the POS network alone; a backup every night"
  "$POS_SYSROOT/usr/local/bin/hubctl" firewall on "$LAN" --yes \
    || echo "warning: the API answers every address that reaches this hub: sudo hubctl firewall on $LAN" >&2
  "$POS_SYSROOT/usr/local/bin/hubctl" backup nightly on \
    || echo "warning: no backup is made by itself: sudo hubctl backup nightly on" >&2
else
  # Which networks reach the API stays what the hub's owner said. The rule that says it names the interfaces
  # of the services' own networks, and `compose up` above may have made those anew: it is put in place as it
  # was said, once more. Nothing at all on a hub whose owner named no networks.
  "$POS_SYSROOT/usr/local/bin/hubctl" firewall apply \
    || echo "warning: the rule that says which networks reach the API is not in place: sudo hubctl firewall apply" >&2
fi
# The watch that starts the hub again when it stops: on every hub, unless its owner turned it off.
if [[ ! -e "$POS_HOME/watch.off" ]]; then
  "$POS_SYSROOT/usr/local/bin/hubctl" watch on > /dev/null \
    || echo "warning: nothing starts the hub again when it stops: sudo hubctl watch on" >&2
fi

ip=$(hostname -I | awk '{print $1}')
cat << DONE

Hub $HUB_NAME is up.
  API:       http://$ip:8000/health   (also http://$HUB_NAME.local:8000 on this network)
  https:     the screens reach the hub encrypted once they have taken its authority (docs/tls.md): sudo hubctl tls
  Found:     a POS device being set up on this network finds this hub by itself (shown in its Settings)
  Services:  hubctl status | hubctl logs | hubctl update | hubctl backup   (docs/hub-operations.md)
  Copies:    sudo hubctl copies   keeps one of this hub on a Mac, every hour; a new hub in the place of one that is
             gone: sudo hubctl copies back   (docs/hub-copies.md)
  Secrets:   ${POS_HOME#"$POS_SYSROOT"}/.env (root only)
  Data:      docker volume pos_pos-db
  Firewall:  SSH from $SSH_FROM; time (NTP) and mDNS from $LAN; the API: sudo hubctl firewall status
Point the POS devices on this network at http://$ip:8000. Log out and in again for docker group membership.
DONE
if [[ -n "$OWNER_PIN_MADE" ]]; then
  cat <<OWNER_MADE

Sign in as $OWNER, the owner, with the PIN $OWNER_PIN. It is shown this once: there was no terminal to ask for
one at. Then give yourself another, and add everybody else: Location, Staff and PINs.
OWNER_MADE
elif [[ -n "$NEW_HUB" ]]; then
  cat <<OWNER_TYPED

Sign in as $OWNER, the owner, with the PIN you typed. Then add everybody else: Location, Staff and PINs.
OWNER_TYPED
else
  echo
  echo "Who signs in on this hub: sudo hubctl staff"
  echo "Left as they were on a hub in use, yours to turn on:"
  echo "  sudo hubctl firewall status      who reaches the API now; then  sudo hubctl firewall on <networks>"
  echo "  sudo hubctl backup nightly on    a backup every night"
fi
unset OWNER_PIN
