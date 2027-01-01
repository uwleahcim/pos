# shellcheck shell=bash
# A copy of the whole hub on another computer of the restaurant: what `hubctl copies` does (docs/hub-copies.md).
# hubctl reads this file in, and it uses hubctl's own names (POS_HOME, compose, put, env_get, backup_write ...).
#
# The night's backups are on the hub's own disk and go with it. So every hour the hub makes one file of itself:
# the database as it is now, and what a new computer needs beside it to be the same hub (its file of secrets, the
# secret its keys are sealed with, its keys for Apple and the PBX). The file is locked here, with the recovery key
# (`pos.copies`), and sent to a Mac in the office, where `pos-copies` takes it in and keeps the old ones for a while.
#
#   $COPIES/key          the recovery key, for `hubctl copies key` to show again; `typed` once somebody typed it back
#   $COPIES/as           the name the copies go by: the hub's, and with _2 behind it on the computer that took its
#                        place, so that what the first one left there is never thinned out by the second
#   $COPIES/to           the computers they go to, user@computer, one a line
#   $COPIES/id_ed25519   the hub's key for them, which opens nothing there but its own copies; known_hosts, who they are
#   $COPIES/at/<to>      the newest copy that is there; <to>.trouble what was wrong the last time
#   $COPIES/out          the newest copy, which waits for the computers that were off
COPIES=$POS_HOME/copies
COPY_OLD=72 # hours without a copy getting anywhere that are trouble: a Mac may be off over a weekend

# A copy is made beside a hub at work, in the middle of dinner as well. What costs something of it (reading the
# database, locking the copy, trying it) gets a quarter of one processor and nothing that a screen waits for. (At full
# speed it took a third of the time, and a tap on a hub with two processors waited for as long as four seconds.)
COPY_SLOWLY=(--cpus 0.25 --cpu-shares 2)

# --- the lock, and the way there --------------------------------------------------------------------------------------
copies_held() { # a container that is there for one program. (Without a log: Docker's would have all of a copy in it)
  docker run --rm -i --pull never --log-driver none --read-only --cap-drop ALL --security-opt no-new-privileges \
    --no-healthcheck --memory 512m "$@"
}
copies_lock() { # key | read | open, which somebody waits for; lock | check, which nobody does
  local -a slowly=()
  case $1 in lock | check) slowly=("${COPY_SLOWLY[@]}") ;; esac
  copies_held --network none "${slowly[@]}" pos-backend:local python -m pos.copies "$1"
}
copies_keys() { # what the API keeps its secrets in (the volume /keys): `out` as a tar, or `in`, in the place of what is there
  case $1 in
    out) copies_held --network none -v pos_pos-keys:/keys:ro pos-backend:local tar -C /keys -cf - . < /dev/null ;;
    in)
      copies_held --network none -v pos_pos-keys:/keys pos-backend:local \
        sh -c 'find /keys -mindepth 1 -delete && tar -C /keys -xf -'
      ;;
  esac
}
copies_dump() { # the hub's database as it is now, packed, as `hubctl restore` takes it: read over the database's own network
  local db image
  db=$(compose ps -q db) && [[ -n "$db" ]] && image=$(docker inspect -f '{{.Config.Image}}' "$db") || return 1
  PGPASSWORD=$(env_get POSTGRES_PASSWORD) copies_held "${COPY_SLOWLY[@]}" --network "container:$db" -e PGPASSWORD \
    --user postgres --tmpfs /var/lib/postgresql/data --entrypoint pg_dump "$image" -h 127.0.0.1 -U pos -Z 6 pos < /dev/null
}
copies_ssh() { # TO REQUEST...: as the hub's key gets in there
  local to=$1
  shift
  ssh -i "$COPIES/id_ed25519" -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=15 -o ServerAliveInterval=15 \
    -o ServerAliveCountMax=4 -o StrictHostKeyChecking=yes -o UserKnownHostsFile="$COPIES/known_hosts" "$to" "$*"
}
copies_wrong() { # CODE SAID: what was wrong over there, for a person
  case $1 in
    5) echo "it said: ${2##*pos-copies: }" ;; # a clock is wrong: there is a newer one there, or that day is not there yet
    6) echo "there is not the room for it on that computer's disk" ;;
    7) echo "it did not get there whole" ;;
    255)
      case $2 in
        *"IDENTIFICATION HAS CHANGED"* | *"Host key verification failed"*)
          echo "another computer answers there than before. If that Mac was set up anew: hubctl copies to it once more" ;;
        *"Permission denied"*)
          echo "it does not take the hub's key any more: hubctl copies to it once more" ;;
        *) echo "it did not answer. Is it on and awake, and is Remote Login on (System Settings, General, Sharing)?" ;;
      esac
      ;;
    *) echo "it said: $(tail -n 1 <<< "$2")" ;;
  esac
}
copies_alone() { # WAIT: one at a time; fails when another is still at it after so many seconds
  install -d -m 0755 "$POS_SYSROOT/run"
  exec 8> "$POS_SYSROOT/run/pos-copies.lock"
  flock -w "$1" 8
}
copies_hub() { sed 's/_.*//' "$COPIES/as"; } # the hub's name, whichever computer it is on
copies_moment() { # a copy's or a backup's name, as the moment it is of: 2026-12-27 11:20
  sed -nE 's/^.*([0-9]{4})([0-9]{2})([0-9]{2})-([0-9]{2})([0-9]{2})[0-9]{2}.*$/\1-\2-\3 \4:\5/p' <<< "$1"
}

# --- a copy, and sending it --------------------------------------------------------------------------------------------
copies_folders() { # FROM: the folders under it that a copy holds, and what of this one is the hub's and not the day's
  local from=$1 name
  for name in apns pbx pbx-recordings copies/{as,key,typed,to,id_ed25519,id_ed25519.pub,known_hosts}; do
    [[ ! -e "$from/$name" ]] || printf '%s\n' "$name"
  done
}
copies_gather() { # INTO: the hub's secrets, as a copy holds them
  cp "$POS_HOME/.env" "$1/env" || return 1
  copies_keys out > "$1/keys.tar" || return 1
  copies_folders "$POS_HOME" | tar -C "$POS_HOME" --numeric-owner -cf "$1/folders.tar" -T -
}
copies_reads() { # the lock on what changes the database, in the place of the one on the whole hub: the watch looks on
  exec 7> "$POS_SYSROOT/run/pos-copy.lock"
  flock -n 7 && exec 9>&-
}
copies_make() { # the hub as it is now, locked, as the one file of $COPIES/out; says why and fails when it cannot be made
  local work dump name size free
  size=$(backup_files | head -n 1)
  [[ -z "$size" ]] || size=$(($(stat -c %s "$size") / 1024))
  free=$(df -Pk "$COPIES" 2> /dev/null | awk 'NR == 2 {print $4}')
  if [[ "$free" =~ ^[0-9]+$ ]] && ((free < 1048576 + ${size:-0} * 2)); then
    echo "there is not the room on the hub's own disk to make one"
    return 1
  fi
  rm -rf "$COPIES"/in.* # what one that was cut off left behind
  install -d -m 0700 "$COPIES/at" "$COPIES/out"
  work=$(mktemp -d "$COPIES/in.XXXXXX") || return 1
  dump=$(date +%Y%m%d-%H%M%S)
  name=$(cat "$COPIES/as")-$dump.age
  dump=pos-$dump.sql.gz
  if ! { db_up && copies_dump > "$work/$dump"; }; then
    rm -rf "$work"
    echo "the hub's database could not be read (hubctl status says how it stands)"
    return 1
  fi
  exec 7>&- # an update that waited for this goes on
  printf '%s\n' "copy 1" "hub $(copies_hub)" "node $(env_get POS_NODE)" "at $(copies_moment "$name")" \
    "addresses $(hostname -I 2> /dev/null || true)" "source $(src_git rev-parse HEAD 2> /dev/null || true)" > "$work/about"
  # Locked, and opened again at once, to see that all of a hub is in it and that its database unpacks and is whole.
  if copies_gather "$work" \
    && { cat "$COPIES/key" && tar -C "$work" -cf - about env keys.tar folders.tar "$dump"; } \
    | copies_lock lock > "$work/locked" \
    && cat "$COPIES/key" "$work/locked" | copies_lock check; then
    mv -f "$work/locked" "$COPIES/out/$name" && find "$COPIES/out" -mindepth 1 ! -name "$name" -delete
    rm -rf "$work"
    return 0
  fi
  rm -rf "$work"
  echo "it could not be locked and opened again (sudo hubctl copies now shows what is wrong)"
  return 1
}
copies_give() { # TO: the newest copy goes there, unless it has it. Fails when it does not take it; $COPIES/at says how it went
  local to=$1 file name size sum said code=0
  file=$(find "$COPIES/out" -maxdepth 1 -type f -name '*.age' | head -n 1)
  name=${file##*/}
  [[ -n "$name" && "$(cat "$COPIES/at/$to" 2> /dev/null || true)" != "$name" ]] || return 0
  size=$(stat -c %s "$file")
  sum=$(sha256sum < "$file")
  sum=${sum%% *}
  said=$(copies_ssh "$to" put "$name" "$size" "$sum" < "$file" 2>&1) || code=$?
  if ((code == 0)) && grep -qxF "kept $name $sum" <<< "$said"; then
    printf '%s\n' "$name" > "$COPIES/at/$to"
    rm -f "$COPIES/at/$to.trouble"
    return 0
  fi
  copies_wrong "$code" "$said" > "$COPIES/at/$to.trouble"
  return 1
}
copies_go() { # a copy of the hub as it is now, to every computer. Fails when one of them has not got it
  local to wrong=0
  local -a all
  # (not under an update or a restore, which take the database away from under it; and they wait for it: copy_read)
  if ! (alone "$1" && copies_reads && copies_make > "$COPIES/trouble.tmp"); then
    [[ ! -s "$COPIES/trouble.tmp" ]] || mv -f "$COPIES/trouble.tmp" "$COPIES/trouble"
    wrong=1
  else
    rm -f "$COPIES/trouble"
  fi
  rm -f "$COPIES/trouble.tmp"
  mapfile -t all < "$COPIES/to"
  for to in "${all[@]}"; do copies_give "$to" || wrong=1; done
  return "$wrong"
}

# --- how it stands -----------------------------------------------------------------------------------------------------
copies_away() { # when the newest copy that is anywhere got there, in seconds; nothing when none ever did
  local to
  [[ -s "$COPIES/to" ]] || return 0
  while IFS= read -r to; do stat -c %Y "$COPIES/at/$to" 2> /dev/null || true; done < "$COPIES/to" | sort -n | tail -n 1
}
copies_old() { # for how many hours none has got anywhere, once that is trouble
  local since hours
  [[ -s "$COPIES/to" ]] || return 0
  since=$(copies_away)
  [[ -n "$since" ]] || since=$(stat -c %Y "$COPIES/key") # none yet: since this was set up
  hours=$((($(date +%s) - since) / 3600))
  ((hours < COPY_OLD)) || echo "$hours"
}
copies_note() { # the same for the app, as a part of the watch's note
  local at to=0
  [[ ! -s "$COPIES/to" ]] || to=$(wc -l < "$COPIES/to")
  at=$(copies_away)
  printf '{"to":%s,"at":%s,"old":%s}' "$to" "${at:-null}" "$([[ -n "$(copies_old)" ]] && echo true || echo false)"
}
copies_line() { # the same for hubctl status, in one line
  local at
  if [[ ! -s "$COPIES/to" ]]; then
    echo "none away from this hub: a disk that dies takes the backups with it (hubctl copies)"
    return 0
  fi
  at=$(copies_away)
  if [[ -z "$at" ]]; then
    echo "=> none has got anywhere yet (hubctl copies)"
  else
    echo "$([[ -z "$(copies_old)" ]] || echo "=> ")the last one went at $(date -d "@$at" '+%Y-%m-%d %H:%M') (hubctl copies)"
  fi
}
copies_status() {
  local to has wrong
  if [[ ! -s "$COPIES/to" ]]; then
    echo "No copy of this hub is kept anywhere else. Its backups are on its own disk, and go with it when it dies."
    echo
    echo "A Mac that is mostly on can take one every hour. Not the Mac that this hub itself runs on. On that Mac:"
    echo "System Settings, General, Sharing, the (i) beside Remote Login, and turn it on. It then shows a line that"
    echo "begins with ssh; what comes after the ssh goes here:"
    echo
    echo "  sudo hubctl copies to mike@mikes-mac.local"
    return 0
  fi
  echo "Every hour a copy of this whole hub goes to:"
  while IFS= read -r to; do
    has=$(copies_moment "$(cat "$COPIES/at/$to" 2> /dev/null || true)")
    wrong=$(cat "$COPIES/at/$to.trouble" 2> /dev/null || true)
    if [[ -n "$has" ]]; then echo "  $to, which has the hub as it was at $has"; else echo "  $to, which has none yet"; fi
    [[ -z "$wrong" ]] || echo "  => the last time ($(date -r "$COPIES/at/$to.trouble" '+%Y-%m-%d %H:%M')) $wrong"
  done < "$COPIES/to"
  if [[ -s "$COPIES/trouble" ]]; then
    echo "=> No new one could be made ($(date -r "$COPIES/trouble" '+%Y-%m-%d %H:%M')): $(cat "$COPIES/trouble")"
  fi
  echo "Only the recovery key opens one (sudo hubctl copies key shows it)."
  [[ -e "$COPIES/typed" ]] || echo "=> Nobody has typed that key back yet. Without it the copies are worth nothing: is it on paper?"
}

# --- setting it up -----------------------------------------------------------------------------------------------------
copies_units() { # what sends one every hour, as systemd is told it
  local units=$POS_SYSROOT/etc/systemd/system
  put 0644 "$units/pos-copies.service" << 'UNIT'
[Unit]
Description=POS hub: a copy of the hub to another computer (hubctl copies)
After=docker.service network-online.target
Wants=docker.service network-online.target

[Service]
Type=oneshot
# after a start of the machine Docker is up before PostgreSQL is: the copy waits this long for it (seconds)
Environment=POS_DB_WAIT=180
# (the - : a Mac that is off is no failure of the hub's; hubctl copies and the app say how it stands)
ExecStart=-/usr/local/bin/hubctl copies send
TimeoutStartSec=50min
Nice=15
IOSchedulingClass=idle
UNIT
  put 0644 "$units/pos-copies.timer" << 'UNIT'
[Unit]
Description=POS hub: a copy of the hub to another computer, every hour

[Timer]
OnCalendar=*-*-* *:15:00
RandomizedDelaySec=5min
Persistent=true

[Install]
WantedBy=timers.target
UNIT
}
copies_on() {
  copies_units
  systemctl daemon-reload
  systemctl enable --now pos-copies.timer
}
copies_off() {
  systemctl disable --now pos-copies.timer 2> /dev/null || true
  rm -f "$POS_SYSROOT"/etc/systemd/system/pos-copies.{service,timer}
  systemctl daemon-reload
}
copies_by_itself() { # at an update: the units as this hubctl has them, where copies go out
  if [[ -s "$COPIES/to" ]] && systemctl is-enabled --quiet pos-copies.timer 2> /dev/null; then
    if copies_units; then systemctl daemon-reload || true; fi
  fi
}
copies_put_there() { # what is run on the Mac, once, by the person whose password opened it
  local line
  line="restrict,command=\"/bin/sh ~/.pos-copies/pos-copies for $(copies_hub)\" $(cat "$COPIES/id_ed25519.pub")"
  cat << 'THERE'
set -eu
umask 077
mkdir -p ~/.pos-copies
chmod 700 ~/.pos-copies
[ -d ~/.ssh ] || mkdir -m 700 ~/.ssh
cat > ~/.pos-copies/new << 'THAT_IS_ALL_OF_IT'
THERE
  cat "$POS_HOME/src/infra/hub/copies/pos-copies"
  cat << THERE
THAT_IS_ALL_OF_IT
mv -f ~/.pos-copies/new ~/.pos-copies/pos-copies
[ -e ~/.ssh/authorized_keys ] || { : > ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys; }
{ grep -vF '$(cut -d ' ' -f 2 "$COPIES/id_ed25519.pub")' ~/.ssh/authorized_keys || true; echo '$line'; } > ~/.pos-copies/keys
cat ~/.pos-copies/keys > ~/.ssh/authorized_keys
rm -f ~/.pos-copies/keys
echo pos-copies is here
THERE
}
copies_met() { # TO: puts the hub's part on that computer and sees that the hub's key gets in. Says why it did not
  local to=$1 said code=0
  # (nothing of what it says is kept back: it may ask for a password, or say why it does not take one)
  said=$(copies_put_there | ssh -o ConnectTimeout=15 -o StrictHostKeyChecking=accept-new \
    -o UserKnownHostsFile="$COPIES/known_hosts" "$to" 'sh -s') || code=$?
  if [[ "$said" != *"pos-copies is here"* ]]; then
    if ((code == 255)); then
      echo "Nothing was set up: $to did not let the hub in (above). Is it on, is Remote Login on there (System" >&2
      echo "Settings, General, Sharing), and is it the name and the password that you sign in with on that Mac?" >&2
      if [[ -n "$(ssh-keygen -F "${to#*@}" -f "$COPIES/known_hosts" 2> /dev/null)" ]]; then
        echo "If that Mac was set up anew since the hub first met it: sudo ssh-keygen -R ${to#*@} -f $COPIES/known_hosts" >&2
        echo "and then once more." >&2
      fi
    else
      echo "Nothing was set up: $to let the hub in, and could not be given what it needs (above)." >&2
    fi
    return 1
  fi
  code=0
  said=$(copies_ssh "$to" about 2>&1 < /dev/null) || code=$?
  if ((code != 0)); then
    echo "$to has what it needs, and does not let the hub in with the hub's own key. What was said:" >&2
    tail -n 4 <<< "$said" | sed 's/^/  /' >&2
    return 1
  fi
}
copies_typed() { # shows the recovery key, and has it typed back from the paper
  local typed
  echo
  echo "Every copy is locked, and only THIS KEY opens one:"
  echo
  echo "      $(cat "$COPIES/key")"
  echo
  echo "Write it on paper now, or put it where you keep your passwords. When the hub is gone, what the hub knew of"
  echo "it is gone too, and without the key nobody can open a copy: not you, not anybody."
  echo
  read -r -p "Is it written down? Press Enter, and it goes off the screen. " typed || true
  [[ ! -t 1 ]] || printf '\033[H\033[2J\033[3J'
  for _ in 1 2 3; do
    read -r -p "Now type it from there, to be sure that it is right: " typed || break
    [[ -n "$typed" ]] || break
    typed=$(copies_lock read <<< "$typed") || continue # (it says itself what is wrong with it)
    if [[ "$typed" == "$(cat "$COPIES/key")" ]]; then
      : > "$COPIES/typed"
      echo "That is the key."
      return 0
    fi
    echo "That is not the key."
  done
  echo "=> The key was not typed back, so nobody knows whether what is on paper is right. sudo hubctl copies key"
  echo "   shows it again and asks for it. Copies are made all the same."
}
copies_begin() { # TO
  local to=$1 hub
  [[ "$to" =~ ^[A-Za-z0-9_][A-Za-z0-9._-]*@[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || {
    echo "The Mac is named as its page Remote Login shows it after the ssh: sudo hubctl copies to mike@mikes-mac.local" >&2
    return 2
  }
  install -d -m 0700 "$COPIES" "$COPIES/at" "$COPIES/out"
  if [[ ! -s "$COPIES/as" ]]; then
    hub=$(env_get POS_NODE)
    [[ "$hub" =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ ]] || hub=hub
    printf '%s\n' "$hub" > "$COPIES/as"
  fi
  # (whose they are is said, and not left to the umask: where a folder has a default ACL that counts for nothing,
  # ssh-keygen makes a key that others may read, and ssh does not use such a one)
  [[ -f "$COPIES/id_ed25519" ]] \
    || ssh-keygen -q -t ed25519 -N '' -C "pos-copies-$(copies_hub)" -f "$COPIES/id_ed25519" || return 1
  chmod 0600 "$COPIES/id_ed25519"
  if [[ ! -s "$COPIES/key" ]]; then
    copies_lock key < /dev/null > "$COPIES/key.new" && chmod 0600 "$COPIES/key.new" \
      && mv -f "$COPIES/key.new" "$COPIES/key" || return 1
  fi
  echo "What takes the copies is put on $to: a small program, and a line that lets this hub's key run it and"
  echo "nothing else there. It asks for the password of $to, this once."
  copies_met "$to" || return 1
  grep -qxF "$to" "$COPIES/to" 2> /dev/null || printf '%s\n' "$to" >> "$COPIES/to"
  [[ -e "$COPIES/typed" ]] || copies_typed
  echo "Making a copy of the hub as it is now, and sending it (slowly, so that no screen feels it: some minutes)..."
  copies_on
  copies_now || return 1
  echo
  echo "From now on one goes there every hour by itself, and when that Mac was off, once it is on again. How they"
  echo "stand: sudo hubctl copies, and in the app, for a manager. When this hub is gone: docs/hub-copies.md."
}
copies_now() { # a copy at once, with what came of it
  local to wrong=0
  copies_alone 600 || { echo "Another copy is still on its way (hubctl copies)." >&2; return 1; }
  copies_go 600 || wrong=1
  if [[ -s "$COPIES/trouble" ]]; then echo "=> No copy could be made: $(cat "$COPIES/trouble")."; fi
  while IFS= read -r to; do
    if [[ -s "$COPIES/at/$to.trouble" ]]; then
      echo "=> $to has not got it: $(cat "$COPIES/at/$to.trouble"). It is tried again every hour."
    elif [[ ! -s "$COPIES/trouble" ]]; then
      echo "$to has it: $(cat "$COPIES/at/$to") ($(du -h "$COPIES/out/$(cat "$COPIES/at/$to")" | cut -f 1)), in the folder \"POS copies\" there"
    fi
  done < "$COPIES/to"
  return "$wrong"
}
copies_end() { # TO, or nothing for all of them
  local to=$1 left
  if [[ -n "$to" ]] && ! grep -qxF "$to" "$COPIES/to" 2> /dev/null; then
    echo "No copies go to $to (hubctl copies)." >&2
    return 1
  fi
  left=$([[ -z "$to" ]] || grep -vxF "$to" "$COPIES/to" || true)
  if [[ -n "$left" ]]; then
    put 0600 "$COPIES/to" <<< "$left"
    rm -f "$COPIES/at/$to" "$COPIES/at/$to.trouble"
    echo "No more copies go to $to."
  else
    copies_off
    rm -f "$COPIES/to" "$COPIES/trouble"
    find "$COPIES/at" "$COPIES/out" -mindepth 1 -delete 2> /dev/null || true
    echo "No more copies of this hub are made."
  fi
  echo "The ones that are there stay, and the recovery key opens them. To take the hub's part off that Mac: delete its"
  echo "folder .pos-copies, and in the file .ssh/authorized_keys the line that ends in pos-copies-$(copies_hub)."
}

# --- a new computer in the place of the hub that is gone ---------------------------------------------------------------
# What a machine has of its own and keeps: the password its database was made with, its name and its addresses, how
# much memory it gives, the port or the folder the old POS is read from. Everything else in /opt/pos/.env is the hub's.
COPIES_OWN='POSTGRES_PASSWORD|POS_NODE|POS_TLS_NAMES|POS_DOOR_BIND|POS_OLDPOS_[A-Z]+|POS_DB_MEMORY|POS_API_MEMORY|POS_API_FROM|COMPOSE_PROFILES'
copies_secrets() { # FROM [all]: the secrets as copies_gather gathered them there, in the place of the ones this machine has
  if [[ "${2:-}" == all ]]; then # this machine's own, from before: every line of them
    put 0600 "$POS_HOME/.env" < "$1/env" || return 1
  else
    {
      grep -E "^($COPIES_OWN)=" "$POS_HOME/.env" || true
      grep -vE "^($COPIES_OWN)=" "$1/env" || true
    } | put 0600 "$POS_HOME/.env" || return 1
  fi
  copies_keys in < "$1/keys.tar" || return 1
  hub_folders
  install -d -m 0700 "$COPIES"
  # (what is in the folders, never the folders: a service that runs has them mounted)
  find "$POS_HOME"/{apns,pbx,pbx-recordings,copies} -mindepth 1 -delete || return 1
  tar -C "$POS_HOME" --numeric-owner -xpf "$1/folders.tar"
}
copies_reach() { # ENV: who reaches the hub's API is what that file of secrets says
  local self nets
  self=$(readlink -f "$0")
  nets=$(sed -n 's/^POS_API_FROM=//p' "$1" | tail -n 1)
  if [[ -n "$nets" ]]; then bash "$self" firewall on "$nets" --yes; else bash "$self" firewall off; fi || true
}
copies_undo() { # `hubctl restore undo` after that: what this computer had of its own goes back in with its database
  local before=$POS_HOME/before-copy
  [[ -d "$before" ]] || return 0
  if ! copies_secrets "$before" all; then
    echo "What this computer had of its own beside the database could not all be put back (above). It is in $before." >&2
    return 1
  fi
  copies_reach "$before/env"
  if [[ -s "$COPIES/to" ]]; then copies_on; else copies_off; fi
  rm -rf "$before"
  compose up -d --remove-orphans || true
}
copies_fetch() { # TO WHICH INTO: the newest copy that is on that computer (WHICH names a hub, or one copy)
  local to=$1 which=$2 into=$3 ask code=0 said at name size sum
  [[ "$to" =~ ^[A-Za-z0-9_][A-Za-z0-9._-]*@[A-Za-z0-9][A-Za-z0-9._-]*$ && "$which" =~ ^[a-z0-9_-]*(\.age)?$ ]] || return 2
  if [[ "$which" == *.age ]]; then ask=$which; else ask="newest $which"; fi
  echo "Fetching the copy from $to. It asks for that computer's password."
  ssh -o ConnectTimeout=15 -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile="$into/known_hosts" "$to" \
    "/bin/sh .pos-copies/pos-copies get $ask" < /dev/null > "$into/got" || code=$?
  case $code in
    0) ;;
    2 | 4 | 126 | 127) echo "There is no such copy on $to." >&2 && return 1 ;;
    *) echo "No copy could be fetched from $to (above)." >&2 && return 1 ;;
  esac
  # (its name, its size and its sum are a line in front of it; and what that Mac's shell says by itself, in front of that)
  said=$(LC_ALL=C grep -abm1 -E '^[a-z0-9_-]+\.age [0-9]+ [0-9a-f]{64}$' "$into/got" || true) # its place:the line
  at=${said%%:*}
  said=${said#*:}
  read -r name size sum <<< "$said"
  tail -c "+$((${at:-0} + ${#said} + 2))" "$into/got" | head -c "${size:-0}" > "$into/copy" || true
  if [[ -z "$sum" || "$(sha256sum < "$into/copy")" != "$sum "* ]]; then
    echo "The copy did not get here whole. Once more, please." >&2
    return 1
  fi
  rm -f "$into/got"
  echo "It is here: $name"
}
copies_open() { # FILE INTO: asks for the recovery key and unpacks the copy
  local typed code
  for _ in 1 2 3; do
    read -r -p "The recovery key of that hub: " typed || break
    code=0
    { printf '%s\n' "$typed" && cat "$1" 2> /dev/null; } | copies_lock open > "$2/plain" || code=$?
    case $code in
      0) tar -C "$2" -xf "$2/plain" && rm -f "$2/plain" && return 0 ;;
      3) continue ;; # (it says itself what is wrong with the key)
    esac
    break
  done
  return 1
}
copies_answers() { # NODE ADDRESSES: the address at which the hub a copy is of still answers; fails when it does not
  local at mine
  mine=" $(hostname -I 2> /dev/null || true) "
  for at in $2; do
    [[ "$at" =~ ^[0-9.]+$ && "$mine" != *" $at "* ]] || continue
    if [[ "$(curl -fsS --max-time 4 "http://$at:8000/health" 2> /dev/null | jq -r '.node' 2> /dev/null)" == "$1" ]]; then
      echo "$at"
      return 0
    fi
  done
  return 1
}
copies_back() { # WHAT [WHICH]: user@computer, or a copy's file
  local what=$1 file work about orders at yes=""
  if [[ ! -s "$POS_HOME/.env" ]] || ! docker image inspect pos-backend:local > /dev/null 2>&1; then
    echo "This computer is no hub yet: infra/hub/bootstrap.sh makes it one, with the name of the one that is gone" >&2
    echo "(docs/hub-copies.md, \"When the hub is gone\")." >&2
    return 1
  fi
  # (what one that a power cut ended left behind lies there unlocked)
  find "$POS_HOME" -maxdepth 1 -type d -name 'back.??????' -mmin +240 -exec rm -rf {} +
  work=$(mktemp -d "$POS_HOME/back.XXXXXX")
  # shellcheck disable=SC2064  # the folder as it is named now
  trap "rm -rf '$work'" EXIT
  file=$work/copy
  if [[ -f "$what" ]]; then file=$what; else copies_fetch "$what" "${2:-}" "$work" || return $?; fi
  copies_open "$file" "$work" || { echo "Nothing was changed." >&2 && return 1; }
  rm -f "$work/copy"
  about=$(cat "$work/about")
  if [[ "$(sed -n 's/^copy //p' <<< "$about")" != 1 ]]; then
    echo "The hub that made this copy was newer than this one: sudo hubctl update, then once more. Nothing was changed." >&2
    return 1
  fi
  if at=$(copies_answers "$(sed -n 's/^node //p' <<< "$about")" "$(sed -n 's/^addresses //p' <<< "$about")"); then
    echo "Nothing was changed: the hub this copy is of still answers, at $at. Two hubs with the same keys both take" >&2
    echo "the online orders and both print them. Turn that one off first." >&2
    return 1
  fi
  echo
  echo "This is $(sed -n 's/^hub //p' <<< "$about") as it was on $(sed -n 's/^at //p' <<< "$about")."
  orders=$(compose exec -T db psql -U pos -d pos -Atq -c "SELECT count(*) FROM orders" 2> /dev/null < /dev/null || true)
  if [[ "$orders" =~ ^[1-9][0-9]*$ ]]; then
    echo "This computer has $orders orders of its own, which would be gone from the POS (sudo hubctl restore undo brings"
    echo "them back)."
  fi
  echo "The hub that it was has to be off for good: two of them would both take the online orders."
  read -r -p "Make this computer that hub? [y/N] " yes || true
  [[ "$yes" =~ ^[Yy] ]] || { echo "Nothing was changed." >&2 && return 1; }
  trap - EXIT # the folder is the second half's now, which goes on when this window closes
  on_its_own copies back --finish "$work"
  copies_finish "$work"
}
copies_finish() { # WORK: the second half, which takes this hub down for a moment
  local work=$1 self dump as
  # shellcheck disable=SC2064  # the folder as it is named now
  trap "rm -rf '$work'" EXIT
  self=$(readlink -f "$0")
  dump=$(find "$work" -maxdepth 1 -name 'pos-*.sql.gz')
  install -d -m 0700 "$work/before"
  if ! copies_gather "$work/before"; then
    echo "What this computer has of its own could not be put aside (above). Nothing was changed." >&2
    return 1
  fi
  compose stop api
  if ! copies_secrets "$work" || ! bash "$self" restore "$dump" --yes; then
    copies_secrets "$work/before" all || true
    compose up -d || true
    echo "The copy was not put in, and this computer is what it was before (above says what was wrong)." >&2
    return 1
  fi
  rm -rf "$POS_HOME/before-copy"
  mv "$work/before" "$POS_HOME/before-copy" # for `hubctl restore undo`
  [[ -z "$(env_get POS_PBX_SSH)" ]] || profile_on pbx
  compose up -d --remove-orphans || true
  copies_reach "$work/env" # as on the old hub: its screens are the ones there are
  if [[ -s "$COPIES/to" ]]; then
    as=$(cat "$COPIES/as")
    [[ "$as" == *_* ]] || as+=_1
    printf '%s_%s\n' "${as%_*}" "$((${as##*_} + 1))" > "$COPIES/as"
    touch "$COPIES/key" # set up here just now: until the first copy has got away there is nothing to say of it
    copies_on
    systemctl start --no-block pos-copies.service || true
  fi
  echo
  echo "This computer is $(sed -n 's/^hub //p' "$work/about") now, as it was on $(sed -n 's/^at //p' "$work/about"). What was rung after that is not in it."
  echo "The screens look for the hub where it was: $(sed -n 's/^addresses //p' "$work/about" | cut -d ' ' -f 1). This computer is at $(hostname -I | cut -d ' ' -f 1)."
  echo "Where the two differ, give this computer the old address, or type the new one on each screen (Settings)."
}

copies_main() { # the words after `hubctl copies`
  local usage="usage: hubctl copies [to <user@mac> | now | key | off [<user@mac>] | back <user@mac>|<file> [<hub>|<copy>]]"
  case "${1:-status}" in
    status) copies_status ;;
    to)
      [[ $# -eq 2 ]] || { echo "$usage" >&2 && return 2; }
      copies_begin "$2"
      ;;
    now | key)
      [[ -s "$COPIES/to" ]] || { copies_status >&2 && return 1; }
      if [[ "$1" == now ]]; then copies_now; else copies_typed; fi
      ;;
    send) # as the timer pos-copies asks it every hour: quiet, and `hubctl copies` says how it went
      [[ -s "$COPIES/to" ]] && copies_alone 0 || return 0
      copies_go 60 # (the watch looks every minute, and is through in a few seconds)
      ;;
    off)
      [[ -d "$COPIES" && $# -le 2 ]] || { copies_status >&2 && return 1; }
      copies_end "${2:-}"
      ;;
    back)
      if [[ "${2:-}" == --finish && -d "${3:-}" ]]; then
        copies_finish "$3"
      elif [[ $# -eq 2 || $# -eq 3 ]]; then
        copies_back "$2" "${3:-}" || { (($? != 2)) || echo "$usage" >&2; return 1; }
      else
        echo "$usage" >&2
        return 2
      fi
      ;;
    *)
      echo "$usage" >&2
      return 2
      ;;
  esac
}
