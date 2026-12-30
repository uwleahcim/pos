"""`hubctl copies`: a copy of the whole hub on a Mac in the office, every hour, and a new computer made that hub
again from it (docs/hub-copies.md).

The real scripts run on both sides, and the real lock: `infra/hub/copies/copies.sh` on the hub, `pos-copies` on the
Mac, `pos.copies` where Docker would run it. Only what is between them is stood in for: ssh, which looks the hub's
key up in the Mac's `authorized_keys` and runs what the line there says, as sshd does; and Docker."""

from __future__ import annotations

import fcntl
import gzip
import io
import json
import os
import re
import subprocess
import sys
import time
from collections.abc import Callable
from pathlib import Path

import pytest

from pos.copies import lock

from .rig import DUMP, REPO, Hub, mode

TO = "mike@mikes-mac.local"
POSTGRES = "postgres:16.16-alpine3.24@sha256:f2f98726"
"""The image of the hub's own database."""

# The ssh of a hub that reaches one Mac. Without a key it is a person who types the Mac's password: what is asked
# is run there. With the hub's key it is what the key's line says, whatever is asked.
SSH = r"""
key='' known=''
while [[ "$1" == -* ]]; do
  case "$1" in
    -i) key=$2; shift ;;
    -o) [[ "$2" != UserKnownHostsFile=* ]] || known=${2#*=}; shift ;;
  esac
  shift
done
to=$1; shift
mac="$POS_RIG/macs/$to"
[[ -d "$mac" && ! -e "$mac.off" ]] || { echo "ssh: connect to host ${to#*@}: Operation timed out" >&2; exit 255; }
grep -qs "^${to#*@} " "$known" || echo "${to#*@} ssh-ed25519 AAAAHOSTKEY" >> "$known"
export HOME=$mac
cd "$mac"
runs() { # what somebody has their shell say at every start and every end stands around the Mac's answer
  [[ -e "$mac.talks" ]] || exec "$@"
  printf 'Welcome to this Mac!\nBe kind.\n'
  "$@"; local code=$?
  printf 'Come back soon.\n'
  exit "$code"
}
if [[ -n "$key" ]]; then
  if [[ "$(stat -c %a "$key")" != 600 ]]; then # a key that others may read is not used
    printf 'Load key "%s": bad permissions\n%s: Permission denied (publickey).\n' "$key" "$to" >&2
    exit 255
  fi
  body=$(cut -d ' ' -f 2 "$key.pub")
  line=$(grep -sF "$body" .ssh/authorized_keys) || { echo "$to: Permission denied (publickey)." >&2; exit 255; }
  [[ "$line" == 'restrict,command="'* ]] || { echo "a key that opens a shell" >&2; exit 99; }
  line=${line#*command=\"}
  export SSH_ORIGINAL_COMMAND="$*"
  runs sh -c "${line%%\"*}"
fi
[[ ! -e "$mac.no-password" ]] || { echo "$to: Permission denied (publickey,password)." >&2; exit 255; }
runs sh -c "$*"
"""

# The lock itself, where Docker would run it. (A key is made hard to guess by a sum that takes a quarter of a second
# each time. How hard is written in each copy, and here it is not: what that sum is worth is tests/test_copies.py's.)
LOCK = (
    f'PYTHONPATH="{REPO}/backend/src" exec "{sys.executable}" -c '
    '"import sys; from pos import copies; copies.WORK = 1; sys.exit(copies.main())" "${@: -1}"'
)


class Copies:
    """A hub that is well and has secrets of its own, and Macs it can reach."""

    def __init__(self, hub: Hub) -> None:
        self.hub = hub
        self.macs = hub.rig / "macs"
        self.keys = hub.rig / "keys"
        self.keys.mkdir()
        (self.keys / "vault.key").write_text("the secret the keys are sealed with\n")
        (self.keys / "tls").mkdir()
        (self.keys / "tls" / "authority.pem").write_text("the authority the screens trust\n")
        for name in ("apns", "pbx", "pbx-recordings"):
            (hub.home / name).mkdir()
        (hub.home / "apns" / "AuthKey_X1.p8").write_text("apple's key\n")
        (hub.home / "pbx" / "id_ed25519").write_text("the tunnel's key\n")
        (hub.home / "pbx-recordings" / "id_ed25519").write_text("the recordings' key\n")
        hub.env_file.write_text(
            "POSTGRES_PASSWORD=0123abcd\nPOS_NODE=pos-hub-mac\nPOS_SECRET=aa11\nPOS_STAFF=o1:Mike:owner:5151\n"
        )
        self.stand_in("10.27.1.81 172.17.0.1 \n")
        self.a_mac(TO)

    def database(self, dump: str = DUMP, *, code: int = 0, first: str = "") -> None:
        """What pg_dump hands out of the hub's database, packed, how it ends, and what it does before that."""
        (self.hub.rig / "dump.sql.gz").write_bytes(gzip.compress(dump.encode()))
        self.hub.rule("docker", has=["run", "pg_dump"], run=first + 'cat "$POS_RIG/dump.sql.gz"', code=code)

    def stand_in(self, addresses: str) -> None:
        """What both computers have between them and the Macs: ssh, and Docker for the lock and the volume of keys."""
        hub = self.hub
        hub.rule("hostname", has=["-I"], out=addresses)
        hub.rule("ssh-keygen", real=True)
        hub.rule("ssh", run=SSH)
        hub.rule("docker", has=["compose", "ps", "-q", "db"], out="d0d0\n")
        hub.rule("docker", has=["inspect", "{{.Config.Image}}", "d0d0"], out=POSTGRES + "\n")
        self.database()
        hub.rule("docker", has=["run", "pos.copies"], run=LOCK)
        hub.rule(
            "docker", has=["run", "tar", "/keys"], like=r"/keys:ro .* -cf - \.$", run='tar -C "$POS_RIG/keys" -cf - .'
        )
        hub.rule(
            "docker", has=["run", "sh"], like=r"-v pos_pos-keys:/keys .*find /keys",
            run='find "$POS_RIG/keys" -mindepth 1 -delete && tar -C "$POS_RIG/keys" -xf -',
        )  # fmt: skip

    @property
    def state(self) -> Path:
        return self.hub.home / "copies"

    @property
    def key(self) -> str:
        return (self.state / "key").read_text().strip()

    def a_mac(self, to: str) -> Path:
        home = self.macs / to
        home.mkdir(parents=True)
        return home

    def there(self, to: str = TO) -> list[str]:
        """The copies on that Mac, the newest last."""
        return sorted(file.name for file in (self.macs / to / "POS copies").glob("*.age"))

    def off(self, to: str = TO) -> None:
        (self.macs / f"{to}.off").touch()

    def on(self, to: str = TO) -> None:
        (self.macs / f"{to}.off").unlink()

    def set_up(self, to: str = TO) -> subprocess.CompletedProcess:
        done = self.hub.hubctl("copies", "to", to)
        assert done.returncode == 0, done.stdout + done.stderr
        return done

    def another_day(self) -> str:
        """It is the next day, for whatever is named by the clock (of one day a Mac keeps the last copy); the moment
        it says it is."""
        self.days = getattr(self, "days", 0) + 1
        now = time.strftime("%Y%m%d-%H%M%S", time.localtime(time.time() + self.days * 86400))
        self.hub.rule("date", like=r"^\+%Y%m%d-%H%M%S$", out=now + "\n")
        self.hub.rule("date", like=r"^\+%Y%m%d$", out=now[:8] + "\n")  # and it is that day on the Mac as well
        return now

    def the_next(self) -> str:
        """The timer's look on the next day."""
        now = self.another_day()
        assert self.hub.hubctl("copies", "send").returncode in (0, 1)
        return now

    def opened(self, copy: Path) -> Path:
        """What is in a copy, unpacked, for whoever has the key."""
        into = self.hub.rig / "opened"
        into.mkdir(exist_ok=True)
        env = {**os.environ, "PYTHONPATH": f"{REPO}/backend/src"}
        plain = subprocess.run(
            [sys.executable, "-m", "pos.copies", "open"],
            input=self.key.encode() + b"\n" + copy.read_bytes(), capture_output=True, check=True, env=env,
        )  # fmt: skip
        subprocess.run(["tar", "-C", str(into), "-xf", "-"], input=plain.stdout, check=True)
        return into


@pytest.fixture
def copies(hub: Hub) -> Copies:
    return Copies(hub)


def test_a_hub_that_has_none_says_what_to_do(copies):
    done = copies.hub.hubctl("copies")
    assert done.returncode == 0
    assert "go with it when it dies" in done.stdout
    assert "Remote Login" in done.stdout and "sudo hubctl copies to mike@mikes-mac.local" in done.stdout


def test_a_mac_is_given_what_takes_the_copies_and_the_first_one(copies):
    done = copies.set_up()
    mac = copies.macs / TO
    # the hub's key may run that one program for that one hub, and nothing else
    (line,) = (mac / ".ssh" / "authorized_keys").read_text().splitlines()
    assert line.startswith('restrict,command="/bin/sh ~/.pos-copies/pos-copies for pos-hub-mac" ssh-ed25519 ')
    assert line.endswith(" pos-copies-pos-hub-mac")
    assert mode(mac / ".ssh" / "authorized_keys") == "0o600"
    assert (mac / ".pos-copies" / "pos-copies").read_text() == (REPO / "infra/hub/copies/pos-copies").read_text()
    (copy,) = copies.there()
    assert re.fullmatch(r"pos-hub-mac-\d{8}-\d{6}\.age", copy)
    assert copy in done.stdout and "has it" in done.stdout
    # the timer goes on with it
    assert copies.hub.asked("systemctl", "enable", "--now", "pos-copies.timer")
    unit = (copies.hub.root / "etc/systemd/system/pos-copies.service").read_text()
    assert "ExecStart=-/usr/local/bin/hubctl copies send" in unit
    # the first time the hub takes that Mac as it finds it, and from then on it has to be that one
    first, *later = copies.hub.asked("ssh", "-o")
    known = f"-o UserKnownHostsFile={copies.state}/known_hosts "
    assert known in first and "-o StrictHostKeyChecking=accept-new " in first
    assert later and all(known in asked and "-o StrictHostKeyChecking=yes " in asked for asked in later)


def test_a_copy_holds_the_whole_hub_and_nobody_reads_it_without_the_key(copies):
    copies.set_up()
    (copies.state / "typed").touch()
    copies.the_next()
    copy = copies.macs / TO / "POS copies" / copies.there()[-1]
    assert b"0123abcd" not in copy.read_bytes() and b"CREATE TABLE" not in copy.read_bytes()
    inside = copies.opened(copy)
    (dump,) = inside.glob("pos-*.sql.gz")
    assert gzip.decompress(dump.read_bytes()).decode() == DUMP
    assert (inside / "env").read_text() == copies.hub.env_file.read_text()
    about = (inside / "about").read_text()
    assert "hub pos-hub-mac\n" in about and "node pos-hub-mac\n" in about
    names = subprocess.run(["tar", "-tf", str(inside / "folders.tar")], capture_output=True, text=True, check=True)
    kept = names.stdout.split()
    assert {"apns/AuthKey_X1.p8", "pbx/id_ed25519", "pbx-recordings/id_ed25519"} <= set(kept)
    # what a new computer needs to go on making copies; and none of the copies
    assert {"copies/key", "copies/typed", "copies/to", "copies/id_ed25519", "copies/known_hosts"} <= set(kept)
    assert not [name for name in kept if name.startswith("copies/out") or name.endswith(".age")]
    keys = subprocess.run(["tar", "-tf", str(inside / "keys.tar")], capture_output=True, text=True, check=True)
    assert "./vault.key" in keys.stdout and "./tls/authority.pem" in keys.stdout


def test_nothing_of_it_is_left_open_on_the_hub(copies):
    cut_off = copies.state / "in.x7Yz12"  # one that a power cut ended
    cut_off.mkdir(parents=True)
    (cut_off / "env").write_text("POS_SECRET=aa11\n")
    copies.set_up()
    assert mode(copies.state) == "0o700"
    left = sorted(str(file.relative_to(copies.state)) for file in copies.state.rglob("*") if file.is_file())
    assert left == sorted(
        ["as", "at/" + TO, "id_ed25519", "id_ed25519.pub", "key", "known_hosts", "out/" + copies.there()[0], "to"]
    )
    for file in copies.state.rglob("*"):
        if file.is_file() and file.suffix != ".pub":
            assert mode(file) == "0o600", file


def test_the_recovery_key_is_shown_and_typed_back(copies):
    done = copies.set_up()
    assert copies.key in done.stdout and re.fullmatch(r"([2-9A-Y]{4}-){3}[2-9A-Y]{4}", copies.key)
    assert "was not typed back" in done.stdout  # nobody was at the terminal
    assert "typed that key back" in copies.hub.hubctl("copies").stdout
    # as people type: small letters, no dashes
    typed = copies.hub.hubctl("copies", "key", input="\n" + copies.key.lower().replace("-", "") + "\n")
    assert typed.returncode == 0 and "That is the key." in typed.stdout
    assert "typed that key back" not in copies.hub.hubctl("copies").stdout


def test_a_key_typed_wrong_is_said(copies):
    copies.set_up()
    wrong = "2222-3333-4444-5555"
    done = copies.hub.hubctl("copies", "key", input=f"\n{copies.key[:-1]}\n{wrong}\nnot a key\n")
    assert "is 16 letters and digits, and that is 15" in done.stderr
    assert "That is not the key." in done.stdout and "was not typed back" in done.stdout
    assert not (copies.state / "typed").exists()


def test_each_time_a_new_one_goes_there(copies):
    copies.set_up()
    (first,) = copies.there()
    second, third = copies.the_next(), copies.the_next()
    assert copies.there() == [first, f"pos-hub-mac-{second}.age", f"pos-hub-mac-{third}.age"]
    # one copy waits on the hub, the newest
    assert [file.name for file in (copies.state / "out").iterdir()] == [f"pos-hub-mac-{third}.age"]


def test_a_mac_that_was_off_gets_the_newest_when_it_is_on(copies):
    copies.set_up()
    first = copies.there()
    copies.off()
    copies.the_next()
    said = copies.hub.hubctl("copies").stdout
    assert "it did not answer. Is it on and awake" in said
    assert copies.there() == first
    copies.on()
    copies.the_next()
    assert len(copies.there()) == 2
    assert "=>" not in copies.hub.hubctl("copies", "key", input="\n" + copies.key + "\n").stdout
    assert "=>" not in copies.hub.hubctl("copies").stdout


def test_one_mac_that_is_off_keeps_nothing_from_the_other(copies):
    copies.set_up()
    copies.a_mac("ben@office.local")
    done = copies.hub.hubctl("copies", "to", "ben@office.local")
    assert done.returncode == 0
    copies.off()
    copies.the_next()
    assert len(copies.there("ben@office.local")) == 2 and len(copies.there()) == 1
    said = copies.hub.hubctl("copies").stdout
    assert said.count("=> the last time") == 1


def test_a_second_mac_opens_with_the_same_key(copies):
    copies.set_up()
    key = copies.key
    copies.hub.hubctl("copies", "key", input="\n" + key + "\n")
    copies.a_mac("ben@office.local")
    done = copies.hub.hubctl("copies", "to", "ben@office.local")
    assert copies.key == key and key not in done.stdout  # it is on paper already


def test_a_mac_that_does_not_let_the_hub_in_changes_nothing(copies):
    (copies.macs / f"{TO}.no-password").touch()
    done = copies.hub.hubctl("copies", "to", TO)
    assert done.returncode == 1
    assert "Nothing was set up" in done.stderr and "Remote Login" in done.stderr
    assert not (copies.state / "to").exists()
    assert not copies.hub.asked("systemctl", "enable")
    assert "No copy of this hub is kept anywhere else" in copies.hub.hubctl("copies").stdout


def test_a_mac_that_lets_a_person_in_and_not_the_hub_s_key_is_said(copies):
    """Remote Login can be told to take passwords alone. Every copy would come to nothing there."""
    copies.hub.rule("ssh", has=["-i"], err=f"{TO}: Permission denied (publickey).\n", code=255)
    done = copies.hub.hubctl("copies", "to", TO)
    assert done.returncode == 1 and "does not let the hub in with the hub's own key" in done.stderr
    assert f"  {TO}: Permission denied (publickey)." in done.stderr  # and what ssh itself says of it
    assert not (copies.state / "to").exists() and not copies.hub.asked("systemctl", "enable")


def test_a_mac_that_could_not_be_given_the_program_is_said(copies):
    copies.hub.rule("ssh", err="mkdir: /Users/mike/.pos-copies: No space left on device\n", code=1)
    done = copies.hub.hubctl("copies", "to", TO)
    assert done.returncode == 1 and "No space left on device" in done.stderr
    assert "let the hub in, and could not be given what it needs" in done.stderr
    assert not (copies.state / "to").exists() and not copies.hub.asked("systemctl", "enable")


def test_no_key_no_copies(copies):
    """What is locked with nothing would be locked for good, or not at all."""
    copies.hub.rule("docker", has=["run", "pos.copies", "key"], code=125, err="docker: no such image\n")
    assert copies.hub.hubctl("copies", "to", TO).returncode == 1
    assert not copies.hub.asked("ssh", "-o") and not (copies.state / "to").exists()
    assert not (copies.state / "key").exists()


def test_a_hub_with_a_name_that_no_file_should_have(copies):
    copies.hub.env_file.write_text(copies.hub.env_file.read_text().replace("pos-hub-mac", "Mike's Hub/1"))
    copies.set_up()
    (copy,) = copies.there()
    assert re.fullmatch(r"hub-\d{8}-\d{6}\.age", copy)


@pytest.mark.parametrize("to", ["mikes-mac.local", "mike@", "mike@mac;reboot", "-oProxyCommand=x@mac", "a b@mac", ""])
def test_what_is_no_mac_is_refused_before_anything_is_asked(copies, to):
    done = copies.hub.hubctl("copies", "to", to)
    assert done.returncode == 2 and "sudo hubctl copies to mike@mikes-mac.local" in done.stderr
    assert not copies.hub.calls("ssh") and not copies.state.exists()


def test_a_mac_set_up_twice_has_one_line_and_keeps_the_others(copies):
    keys = copies.macs / TO / ".ssh" / "authorized_keys"
    keys.parent.mkdir()
    keys.write_text("ssh-ed25519 AAAASOMEBODYELSE mike@phone")  # with no line's end, as people leave them
    copies.set_up()
    copies.set_up()
    lines = keys.read_text().splitlines()
    assert lines[0] == "ssh-ed25519 AAAASOMEBODYELSE mike@phone" and len(lines) == 2
    assert (copies.state / "to").read_text() == TO + "\n"


def test_a_database_that_cannot_be_read_makes_no_copy_and_the_last_one_stays(copies):
    copies.set_up()
    waits = [file.name for file in (copies.state / "out").iterdir()]
    copies.database(DUMP[:40], code=1)
    copies.the_next()
    said = copies.hub.hubctl("copies").stdout
    assert "=> No new one could be made" in said and "database could not be read" in said
    assert [file.name for file in (copies.state / "out").iterdir()] == waits
    assert not list(copies.state.glob("in.*"))
    copies.database()
    copies.the_next()
    assert "could be made" not in copies.hub.hubctl("copies").stdout


def test_a_database_that_is_still_starting_is_waited_for(copies):
    """After a power cut the timer is there before the database is."""
    copies.set_up()
    before = copies.there()
    unit = (copies.hub.root / "etc/systemd/system/pos-copies.service").read_text()
    (wait,) = re.findall(r"^Environment=POS_DB_WAIT=(\d+)$", unit, re.MULTILINE)
    copies.hub.rule("docker", has=["exec", "pg_isready"], run=': > "$POS_RIG/db-is-up"')
    copies.hub.rule("docker", has=["exec", "pg_isready"], code=2, times=2)
    copies.database(first='[[ -e "$POS_RIG/db-is-up" ]] || exit 1; ')
    copies.another_day()
    copies.hub.forget()
    assert copies.hub.hubctl("copies", "send", POS_DB_WAIT=wait).returncode == 0
    assert copies.there() != before and len(copies.hub.asked("docker", "pg_isready")) == 3


@pytest.mark.parametrize(
    "fails",
    [["pos.copies", "check"], ["pos.copies", "lock"], ["tar", "/keys"]],
    ids=["it does not open", "lock", "keys"],
)
def test_a_copy_that_is_not_right_is_not_sent(copies, fails):
    copies.set_up()
    before = copies.there()
    copies.hub.rule("docker", has=["run", *fails], code=4)
    copies.the_next()
    assert copies.there() == before and not list(copies.state.glob("in.*"))
    assert "could not be locked and opened again" in copies.hub.hubctl("copies").stdout


def test_a_copy_without_the_whole_database_is_not_sent(copies):
    """pg_dump said that all was well, and what it handed out ends in the middle."""
    copies.set_up()
    before = copies.there()
    copies.database(DUMP[:60])
    copies.the_next()
    assert copies.there() == before
    assert "=> No new one could be made" in copies.hub.hubctl("copies").stdout


# --- the hub at work meanwhile ----------------------------------------------------------------------------------------


def test_the_database_is_read_from_a_container_of_its_own(copies):
    copies.set_up()
    (run,) = copies.hub.asked("docker", "run", "pg_dump")
    assert "--network container:d0d0 " in run
    assert run.endswith(f" --entrypoint pg_dump {POSTGRES} -h 127.0.0.1 -U pos -Z 6 pos")
    assert "0123abcd" not in run  # the password is not where `ps` shows it to everybody
    assert not copies.hub.asked("docker", "exec", "pg_dump")


def test_a_copy_takes_a_quarter_of_one_processor_so_that_no_screen_feels_it(copies):
    copies.set_up()
    copies.hub.hubctl("copies", "key", input="\n" + copies.key + "\n")

    def held(*words: str) -> bool:
        runs = copies.hub.asked("docker", "run", *words)
        assert runs, words
        return all(" --cpus 0.25 --cpu-shares 2 " in run for run in runs)

    assert held("pg_dump") and held("pos.copies", "lock") and held("pos.copies", "check")
    assert not held("pos.copies", "read")  # a person waits for that one


def test_docker_keeps_nothing_of_what_a_copy_is_made_of(copies, new):
    """Docker writes what a container says to a log on the hub's own disk: every copy twice, once unlocked."""
    assert new.hub.hubctl("copies", "back", TO, input=f"{copies.key}\ny\n").returncode == 0
    runs = copies.hub.asked("docker", "run") + new.hub.asked("docker", "run")
    assert len(runs) > 6 and not [run for run in runs if " --log-driver none " not in run]
    # nor is anything fetched for one: a hub that is without the internet has a copy every hour too
    assert not [run for run in runs if " --pull never " not in run]


def until(true: Callable[[], object]) -> None:
    for _ in range(600):
        if true():
            return
        time.sleep(0.05)
    raise AssertionError("it did not come to that")


class Making:
    """A copy that is being made, for as long as the test likes: its database read, or what is read of it locked."""

    def __init__(self, copies: Copies, *, locking: bool = False) -> None:
        self.hub, self.rig = copies.hub, copies.hub.rig
        waits = ': > "$POS_RIG/at-it"; until [[ -e "$POS_RIG/enough" ]]; do /bin/sleep 0.05; done; '
        if locking:
            self.hub.rule("docker", has=["run", "pos.copies", "lock"], run=waits + LOCK)
        else:
            copies.database(first=waits)
        copies.another_day()
        self.copy = self.start("copies", "send")
        until((self.rig / "at-it").exists)

    def start(self, *words: str, **env: str) -> subprocess.Popen:
        return subprocess.Popen(
            ["bash", str(REPO / "infra/hub/hubctl"), *words],
            env=self.hub.environ(**env), text=True,
            stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        )  # fmt: skip

    def ends(self) -> None:
        (self.rig / "enough").touch()
        assert self.copy.wait(timeout=30) == 0


def test_the_watch_looks_on_while_a_copy_is_made(copies):
    copies.set_up()
    copies.hub.a_backup("pos-20261224-034100.sql.gz")
    making = Making(copies)
    copies.hub.forget()
    assert copies.hub.hubctl("watch", "run").returncode == 0
    assert copies.hub.asked("curl", "http://127.0.0.1:8000/health")
    making.ends()
    assert len(copies.there()) == 2


CHANGES = [("restore", "latest", "--yes"), ("restore", "undo", "--yes"), ("update", "--finish"), ("rollback",)]


@pytest.mark.parametrize("words", CHANGES, ids=" ".join)
def test_what_changes_the_database_waits_until_it_is_read(copies, words):
    """A new version may make a table larger, and waits in the database for whoever reads that table, with every
    screen behind it; a restore takes the database away from under whoever reads it."""
    copies.set_up()
    copies.hub.a_backup("pos-20261224-034100.sql.gz")
    copies.hub.rule("docker", has=["psql"], like="WHERE datname = 'pos_before_restore'", out="1\n")
    making = Making(copies)
    copies.hub.forget()
    other = making.start(*words, POS_ON_ITS_OWN="1")
    until(lambda: copies.hub.asked("flock", "-w", "600", "7"))
    assert not copies.hub.asked("docker", "compose", "stop") and not copies.hub.asked("docker", "compose", "up")
    making.ends()
    said, _ = other.communicate(timeout=60)
    assert other.returncode == 0, said
    assert "A copy of the hub is being made; waiting until its database is read" in said


def test_and_no_longer_than_that(copies):
    """The locking takes as long again as the reading, and nobody has to wait for that."""
    copies.set_up()
    copies.hub.a_backup("pos-20261224-034100.sql.gz")
    making = Making(copies, locking=True)
    done = copies.hub.hubctl("restore", "latest", "--yes")
    assert done.returncode == 0 and "waiting until its database is read" not in done.stdout, done.stdout + done.stderr
    making.ends()


def test_what_waited_too_long_changed_nothing(copies):
    copies.set_up()
    copies.hub.a_backup("pos-20261224-034100.sql.gz")
    making = Making(copies)
    copies.hub.rule("flock", has=["-w"], code=1)
    copies.hub.forget()
    done = copies.hub.hubctl("restore", "latest", "--yes")
    assert done.returncode == 1 and "Nothing was changed: try again in a while" in done.stderr
    assert not copies.hub.asked("docker", "compose", "stop")
    making.ends()


def test_a_hub_that_is_started_again_waits_for_no_copy(copies):
    copies.set_up()
    making = Making(copies)
    assert copies.hub.hubctl("restart").returncode == 0
    making.ends()


def test_one_copy_at_a_time(copies):
    """The hour is over and the last one is still on its way, over a slow Wi-Fi say: it is let through."""
    copies.set_up()
    making = Making(copies)
    copies.hub.forget()
    assert copies.hub.hubctl("copies", "send").returncode == 0
    assert not copies.hub.asked("docker", "run") and not copies.hub.asked("ssh", "-i")
    making.ends()


def test_a_copy_waits_for_the_watch_to_have_looked(copies):
    """The watch looks every minute, and a copy that is due in that very second is not left out for it."""
    copies.set_up()
    (first,) = copies.there()
    copies.another_day()
    copies.hub.forget()
    with (copies.hub.root / "run" / "pos-hubctl.lock").open("w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        copy = Making.start(copies, "copies", "send")
        until(lambda: copies.hub.asked("flock", "-w", "60"))
        fcntl.flock(lock, fcntl.LOCK_UN)
        assert copy.wait(timeout=30) == 0
    assert copies.there() != [first]


def test_a_full_disk_is_not_filled_for_it(copies):
    """What is left free is a gigabyte, and the room for a copy twice, which is as large as a backup."""
    copies.set_up()
    before = copies.there()
    copies.hub.rule(
        "df", out="Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/sda1 9 9 1048676 99% /\n"
    )
    backup = copies.hub.a_backup("pos-20261224-034100.sql.gz")
    backup.write_bytes(os.urandom(60 * 1024))
    copies.hub.forget()
    copies.the_next()
    assert not copies.hub.calls("docker", "pg_dump") and copies.there() == before
    assert "not the room on the hub's own disk" in copies.hub.hubctl("copies").stdout
    backup.write_bytes(os.urandom(40 * 1024))
    copies.the_next()
    assert copies.there() != before and "not the room" not in copies.hub.hubctl("copies").stdout


def test_while_an_update_is_at_work_none_is_made(copies):
    copies.set_up()
    lock = copies.hub.root / "run" / "pos-hubctl.lock"
    copies.hub.rule("flock", has=["-w"], code=1)  # and is so for longer than a copy waits
    copies.hub.forget()
    with subprocess.Popen(["flock", str(lock), "sleep", "30"]) as other:
        while subprocess.run(["flock", "-n", str(lock), "true"], check=False).returncode == 0:
            time.sleep(0.05)
        copies.the_next()
        other.terminate()
    assert not copies.hub.calls("docker", "pg_dump")
    assert "=> No new one" not in copies.hub.hubctl("copies").stdout  # and that is no trouble


def test_a_hub_whose_clock_is_wrong_is_told(copies):
    """Behind, its copies would push out the ones of the days they claim to be of; ahead, stand in the way of others."""
    copies.set_up()
    (one,) = copies.there()
    for wrong, words in (("20200101-120000", "a newer one"), ("20990101-120000", "a day that is not here yet")):
        copies.hub.rule("date", like=r"^\+%Y%m%d-%H%M%S$", out=wrong + "\n")
        assert copies.hub.hubctl("copies", "send").returncode == 1
        said = copies.hub.hubctl("copies").stdout
        assert words in said and "clock" in said and copies.there() == [one]


def test_the_mac_was_set_up_anew(copies):
    copies.set_up()
    copies.hub.rule(
        "ssh", err="@@@ WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED! @@@\nHost key verification failed.\n", code=255
    )
    copies.the_next()
    assert "another computer answers there than before" in copies.hub.hubctl("copies").stdout


def test_no_more_to_one_and_then_to_nobody(copies):
    copies.set_up()
    copies.a_mac("ben@office.local")
    copies.hub.hubctl("copies", "to", "ben@office.local")
    done = copies.hub.hubctl("copies", "off", TO)
    assert done.returncode == 0 and f"No more copies go to {TO}" in done.stdout
    assert (copies.state / "to").read_text() == "ben@office.local\n"
    assert [file.name for file in (copies.state / "at").iterdir()] == ["ben@office.local"]
    assert not copies.hub.asked("systemctl", "disable")
    key = copies.key
    done = copies.hub.hubctl("copies", "off")
    assert done.returncode == 0 and "No more copies of this hub are made" in done.stdout
    assert copies.hub.asked("systemctl", "disable", "--now", "pos-copies.timer")
    assert not (copies.hub.root / "etc/systemd/system/pos-copies.timer").exists()
    assert not list((copies.state / "at").iterdir()) and not list((copies.state / "out").iterdir())
    assert copies.there()  # they stay
    assert copies.key == key  # and so does what opens them
    copies.hub.forget()
    assert copies.hub.hubctl("copies", "send").returncode == 0
    assert not copies.hub.calls("docker", "pg_dump")


# --- a new computer in the hub's place ------------------------------------------------------------------------------


@pytest.fixture
def new(copies: Copies, tmp_path: Path) -> Copies:
    """A new computer that bootstrap.sh made a hub, beside the Macs of the one that is gone."""
    copies.set_up()
    hub = Hub(tmp_path / "new")
    (hub.rig / "macs").symlink_to(copies.macs)
    fresh = Copies.__new__(Copies)
    fresh.hub, fresh.macs, fresh.keys = hub, copies.macs, hub.rig / "keys"
    fresh.keys.mkdir()
    (fresh.keys / "vault.key").write_text("a new hub's own\n")
    (fresh.keys / "tls").mkdir()
    (fresh.keys / "tls" / "new-hubs.pem").write_text("a new hub's own\n")
    for name in ("apns", "pbx", "pbx-recordings"):
        (hub.home / name).mkdir()
    hub.env_file.write_text(NEW_ENV)
    fresh.stand_in("10.27.1.90 172.17.0.1 \n")
    return fresh


NEW_ENV = """\
POSTGRES_PASSWORD=ffff0000
POS_NODE=pos-hub-new
POS_SECRET=zz99
POS_STAFF=o1:Owner:owner:1234
POS_API_FROM=10.27.1.0/24
"""


def as_it_was(new: Copies) -> None:
    """Nothing of the new computer's own was changed."""
    assert sorted(new.hub.env_file.read_text().splitlines()) == sorted(NEW_ENV.splitlines())
    assert sorted(file.name for file in new.keys.rglob("*")) == ["new-hubs.pem", "tls", "vault.key"]
    assert (new.keys / "vault.key").read_text() == "a new hub's own\n"
    assert not list((new.hub.home / "apns").iterdir()) and not (new.state / "to").exists()
    assert not list(new.hub.home.glob("back.*")), "a copy that was opened was left there, with every secret in it"


def test_a_new_computer_becomes_the_hub_that_is_gone(copies, new):
    new.hub.rule("docker", has=["exec", "psql", "pos_restore"], stdin=True)
    done = new.hub.hubctl("copies", "back", TO, input=f"{copies.key.lower()}\ny\n")
    assert done.returncode == 0, done.stdout + done.stderr
    assert "This is pos-hub-mac as it was on 20" in done.stdout
    assert "The screens look for the hub where it was: 10.27.1.81. This computer is at 10.27.1.90." in done.stdout
    # its database
    (load,) = [c for c in new.hub.calls("docker", "psql") if "pos_restore" in c["argv"] and "-c" not in c["argv"]]
    assert load["stdin"] == DUMP
    # (the API was off before the keys it goes by were exchanged under it)
    order = new.hub.asked("docker")
    (stopped, *_) = [at for at, asked in enumerate(order) if asked.endswith(" stop api")]
    (keys,) = [at for at, asked in enumerate(order) if "find /keys -mindepth 1 -delete" in asked]
    assert stopped < keys
    # its secrets, beside what this machine has of its own
    env = new.hub.env()
    assert env["POSTGRES_PASSWORD"] == "ffff0000" and env["POS_NODE"] == "pos-hub-new"
    assert env["POS_SECRET"] == "aa11" and env["POS_STAFF"] == "o1:Mike:owner:5151"
    assert mode(new.hub.env_file) == "0o600"
    assert sorted(file.name for file in new.keys.rglob("*")) == ["authority.pem", "tls", "vault.key"]
    assert (new.keys / "vault.key").read_text() == (copies.keys / "vault.key").read_text()
    assert (new.hub.home / "apns" / "AuthKey_X1.p8").read_text() == "apple's key\n"
    # and it goes on making copies, to the same Mac, with the same key; the ones of the hub that is gone stay
    assert new.key == copies.key and (new.state / "to").read_text() == TO + "\n"
    assert new.hub.asked("systemctl", "enable", "--now", "pos-copies.timer")
    assert new.hub.asked("systemctl", "start", "--no-block", "pos-copies.service")
    gone = new.there()
    assert new.hub.hubctl("copies", "send").returncode == 0
    (made,) = set(new.there()) - set(gone)
    assert set(gone) < set(new.there()) and made.startswith("pos-hub-mac_2-")
    assert not list(new.hub.home.glob("back.*"))


def test_a_new_computer_is_not_in_trouble_before_it_had_its_time(copies, new):
    """The key came with the copy, and is as old as it was there; none of the copies is this computer's yet."""
    hours_ago(copies.state / "key", 500)
    copies.the_next()
    assert new.hub.hubctl("copies", "back", TO, input=f"{copies.key}\ny\n").returncode == 0
    new.hub.a_backup("pos-20261224-034100.sql.gz")
    assert note_of(new.hub) == {"to": 1, "at": None, "old": False}


def test_and_the_computer_after_that_one(copies, new):
    for answer in ("pos-hub-mac_2", "pos-hub-mac_3"):
        done = new.hub.hubctl("copies", "back", TO, input=f"{copies.key}\ny\n")
        assert done.returncode == 0, done.stdout + done.stderr
        assert "This is pos-hub-mac as it was on 20" in done.stdout
        assert (new.state / "as").read_text() == answer + "\n"
        new.the_next()  # the newest there is this one's now


def test_who_reaches_the_new_hub_is_who_reached_the_old_one(copies, new):
    done = new.hub.hubctl("copies", "back", TO, input=f"{copies.key}\ny\n")
    assert done.returncode == 0, done.stdout + done.stderr
    assert "POS_API_FROM" not in new.hub.env()  # the old one answered everybody, and its screens are on any network
    copies.hub.env_file.write_text(copies.hub.env_file.read_text() + "POS_API_FROM=10.27.1.0/24,172.19.1.0/24\n")
    copies.the_next()
    done = new.hub.hubctl("copies", "back", TO, input=f"{copies.key}\ny\n")
    assert done.returncode == 0, done.stdout + done.stderr
    assert new.hub.env()["POS_API_FROM"] == "10.27.1.0/24,172.19.1.0/24"


def test_a_firewall_that_cannot_be_changed_is_said_as_it_is(copies, new):
    copies.hub.env_file.write_text(copies.hub.env_file.read_text() + "POS_API_FROM=172.19.1.0/24\n")
    copies.the_next()
    new.hub.rule("iptables", code=4)
    done = new.hub.hubctl("copies", "back", TO, input=f"{copies.key}\ny\n")
    assert done.returncode == 0 and "the rule cannot be put in place" in done.stderr
    assert new.hub.env()["POS_API_FROM"] == "10.27.1.0/24"  # which is what this computer still goes by


def test_a_mac_whose_shell_says_something_of_its_own(copies, new):
    (copies.macs / f"{TO}.talks").touch()
    copies.set_up()
    copies.the_next()
    assert "=>" not in copies.hub.hubctl("copies", "key", input="\n" + copies.key + "\n").stdout
    done = new.hub.hubctl("copies", "back", TO, input=f"{copies.key}\ny\n")
    assert done.returncode == 0, done.stdout + done.stderr
    assert f"It is here: {copies.there()[-1]}" in done.stdout


def test_a_copy_that_was_cut_off_on_the_way_is_said(copies, new):
    new.hub.rule("ssh", run=SSH.replace('runs sh -c "$*"', 'sh -c "$*" | head -c 3000'))
    done = new.hub.hubctl("copies", "back", TO, input=f"{copies.key}\ny\n")
    assert done.returncode == 1 and "The copy did not get here whole. Once more, please." in done.stderr
    as_it_was(new)


def test_the_phones_link_is_on_again(copies, new):
    with copies.hub.env_file.open("a") as env:
        env.write("POS_PBX_SSH=root@pbx.example.org\nCOMPOSE_PROFILES=oldpos,pbx\nPOS_OLDPOS_PORT=/dev/ttyUSB0\n")
    copies.the_next()
    done = new.hub.hubctl("copies", "back", TO, input=f"{copies.key}\ny\n")
    assert done.returncode == 0, done.stdout + done.stderr
    env = new.hub.env()
    # but not the cable that is in the old machine
    assert env["COMPOSE_PROFILES"] == "pbx" and "POS_OLDPOS_PORT" not in env


def test_the_wrong_key_changes_nothing(copies, new):
    done = new.hub.hubctl("copies", "back", TO, input="2222-3333-4444-5555\nhello\n2222-3333-4444-7777\n")
    assert done.returncode == 1 and "pipe" not in done.stderr
    assert done.stderr.count("not the recovery key this copy was locked with") == 2
    assert "is 16 letters and digits, and that is 5" in done.stderr and "Nothing was changed" in done.stderr
    as_it_was(new)


def test_only_a_yes_is_a_yes(copies, new):
    for answer in ("n\n", "\n", ""):
        done = new.hub.hubctl("copies", "back", TO, input=f"{copies.key}\n{answer}")
        assert done.returncode == 1 and "Nothing was changed" in done.stderr
        as_it_was(new)


def test_while_the_old_hub_answers_there_is_no_second_one(copies, new):
    new.hub.rule("curl", like=r"http://10\.27\.1\.81:8000/health", out='{"status":"ok","node":"pos-hub-mac"}')
    done = new.hub.hubctl("copies", "back", TO, input=f"{copies.key}\ny\n")
    assert done.returncode == 1 and "still answers, at 10.27.1.81" in done.stderr
    as_it_was(new)


def test_another_hub_at_that_address_is_no_reason_not_to(copies, new):
    new.hub.rule("curl", like=r"http://10\.27\.1\.81:8000/health", out='{"status":"ok","node":"pos-hub-2"}')
    assert new.hub.hubctl("copies", "back", TO, input=f"{copies.key}\ny\n").returncode == 0


def test_a_computer_with_the_old_name_and_address_does_not_take_itself_for_the_old_hub(copies, new):
    """As the guide says to set it up."""
    new.hub.env_file.write_text(NEW_ENV.replace("pos-hub-new", "pos-hub-mac"))
    new.hub.rule("hostname", has=["-I"], out="10.27.1.81 172.17.0.1 \n")
    new.hub.rule("curl", like=r"http://10\.27\.1\.81:8000/health", out='{"status":"ok","node":"pos-hub-mac"}')
    done = new.hub.hubctl("copies", "back", TO, input=f"{copies.key}\ny\n")
    assert done.returncode == 0, done.stdout + done.stderr


def test_a_copy_that_a_newer_hub_made_is_not_guessed_at(copies, new, tmp_path):
    inside = copies.opened(copies.macs / TO / "POS copies" / copies.there()[0])
    (inside / "about").write_text((inside / "about").read_text().replace("copy 1\n", "copy 2\n"))
    plain = subprocess.run(["tar", "-C", str(inside), "-cf", "-", "."], capture_output=True, check=True).stdout
    file = tmp_path / "newer.age"
    with file.open("wb") as copy:
        lock(copies.key, io.BytesIO(plain), copy)
    done = new.hub.hubctl("copies", "back", str(file), input=f"{copies.key}\ny\n")
    assert done.returncode == 1 and "was newer than this one: sudo hubctl update" in done.stderr
    as_it_was(new)


def test_a_database_that_does_not_load_leaves_the_computer_as_it_was(copies, new):
    new.hub.rule("docker", has=["exec", "psql", "pos_restore", "--single-transaction"], code=1)
    done = new.hub.hubctl("copies", "back", TO, input=f"{copies.key}\ny\n")
    assert done.returncode == 1 and "this computer is what it was before" in done.stderr
    as_it_was(new)
    assert new.hub.asked("docker", "compose")[-1].endswith(" up -d")  # and it runs


def test_a_computer_with_orders_of_its_own_is_told(copies, new):
    new.hub.rule("docker", has=["exec", "psql", "SELECT count(*) FROM orders"], out="312\n")
    done = new.hub.hubctl("copies", "back", TO, input=f"{copies.key}\nn\n")
    assert "This computer has 312 orders of its own" in done.stdout


def test_the_wrong_copy_is_undone_with_its_secrets(copies, new):
    assert new.hub.hubctl("copies", "back", TO, input=f"{copies.key}\ny\n").returncode == 0
    new.hub.rule("docker", has=["exec", "psql"], like="SELECT 1 FROM pg_database", out="1\n")
    done = new.hub.hubctl("restore", "undo", "--yes")
    assert done.returncode == 0, done.stdout + done.stderr
    env = new.hub.env()
    assert env["POS_SECRET"] == "zz99" and env["POSTGRES_PASSWORD"] == "ffff0000"
    assert (new.keys / "vault.key").read_text() == "a new hub's own\n"
    assert not (new.hub.home / "before-copy").exists()
    # and it sends no copies of itself under the name of the other hub
    assert not (new.state / "to").exists()
    assert not (new.hub.root / "etc/systemd/system/pos-copies.timer").exists()
    assert new.hub.asked("systemctl", "disable", "--now", "pos-copies.timer")


def test_an_undone_copy_takes_the_phones_link_and_the_networks_with_it(copies, new):
    with copies.hub.env_file.open("a") as env:
        env.write("POS_PBX_SSH=root@pbx.example.org\nPOS_API_FROM=172.19.1.0/24\n")
    copies.the_next()
    before = new.hub.env()
    assert new.hub.hubctl("copies", "back", TO, input=f"{copies.key}\ny\n").returncode == 0
    now = new.hub.env()
    assert now["COMPOSE_PROFILES"] == "pbx" and now["POS_API_FROM"] == "172.19.1.0/24"
    new.hub.rule("docker", has=["exec", "psql"], like="SELECT 1 FROM pg_database", out="1\n")
    done = new.hub.hubctl("restore", "undo", "--yes")
    assert done.returncode == 0, done.stdout + done.stderr
    assert new.hub.env() == before
    assert "answers only 10.27.1.0/24" in done.stdout


def test_a_hub_with_copies_of_its_own_goes_on_making_them_after_an_undo(copies, new):
    """The wrong copy, put on a hub that had its own: the timer stays, and what it sends is this hub's again."""
    new.a_mac("ben@office.local")
    assert new.hub.hubctl("copies", "to", "ben@office.local").returncode == 0
    mine = new.key
    assert new.hub.hubctl("copies", "back", TO, input=f"{copies.key}\ny\n").returncode == 0
    assert new.key == copies.key
    new.hub.rule("docker", has=["exec", "psql"], like="SELECT 1 FROM pg_database", out="1\n")
    assert new.hub.hubctl("restore", "undo", "--yes").returncode == 0
    assert new.key == mine and (new.state / "to").read_text() == "ben@office.local\n"
    assert (new.hub.root / "etc/systemd/system/pos-copies.timer").exists()


def test_what_a_cut_off_one_left_open_on_the_disk_goes(copies, new):
    """A power cut in the middle leaves the copy there unlocked: the next one takes it away, and nobody else's."""
    old, young = new.hub.home / "back.AAAAAA", new.hub.home / "back.BBBBBB"
    for left in (old, young):
        left.mkdir()
        (left / "env").write_text("POS_SECRET=aa11\n")
    hours_ago(old, 5)
    assert new.hub.hubctl("copies", "back", TO, input=f"{copies.key}\nn\n").returncode == 1
    assert not old.exists() and young.exists()


def test_after_another_restore_the_secrets_stay(copies, new):
    assert new.hub.hubctl("copies", "back", TO, input=f"{copies.key}\ny\n").returncode == 0
    assert new.hub.hubctl("restore", "latest", "--yes").returncode == 0
    new.hub.rule("docker", has=["exec", "psql"], like="SELECT 1 FROM pg_database", out="1\n")
    assert new.hub.hubctl("restore", "undo", "--yes").returncode == 0
    assert new.hub.env()["POS_SECRET"] == "aa11"


def test_a_computer_that_is_no_hub_yet(copies, new):
    new.hub.rule("docker", has=["image", "inspect", "pos-backend:local"], code=1)
    done = new.hub.hubctl("copies", "back", TO, input=f"{copies.key}\ny\n")
    assert done.returncode == 1 and "infra/hub/bootstrap.sh" in done.stderr
    assert not new.hub.calls("ssh")


def test_a_mac_with_no_copies(copies, new):
    copies.a_mac("ben@office.local")
    done = new.hub.hubctl("copies", "back", "ben@office.local", input=f"{copies.key}\ny\n")
    assert done.returncode == 1 and "There is no such copy on ben@office.local" in done.stderr
    as_it_was(new)


def test_what_is_no_mac_and_no_file_gets_the_usage(new):
    for words in (["mikes-mac.local"], [TO, "../x"], [], [TO, "pos-hub-mac", "x"]):
        done = new.hub.hubctl("copies", "back", *words)
        assert done.returncode in (1, 2) and "usage: hubctl copies" in done.stderr
    assert not new.hub.calls("ssh")


def test_more_than_one_hub_s_copies_on_one_mac(copies, new):
    folder = copies.macs / TO / "POS copies"
    (folder / "pos-hub-2-20991231-120000.age").write_bytes(b"another hub's")
    done = new.hub.hubctl("copies", "back", TO, "pos-hub-mac", input=f"{copies.key}\ny\n")
    assert done.returncode == 0 and "This is pos-hub-mac" in done.stdout


def test_an_older_copy_by_its_name(copies, new):
    (first,) = copies.there()
    copies.the_next()
    done = new.hub.hubctl("copies", "back", TO, first, input=f"{copies.key}\nn\n")
    assert f"It is here: {first}" in done.stdout
    folder = copies.macs / TO / "POS copies"
    second = first.replace("pos-hub-mac-", "pos-hub-mac_2-")
    (folder / second).write_bytes((folder / first).read_bytes())
    done = new.hub.hubctl("copies", "back", TO, second, input=f"{copies.key}\nn\n")
    assert f"It is here: {second}" in done.stdout


def test_a_copy_that_was_carried_there_as_a_file(copies, new, tmp_path):
    file = tmp_path / "stick" / "a.age"
    file.parent.mkdir()
    file.write_bytes((copies.macs / TO / "POS copies" / copies.there()[0]).read_bytes())
    done = new.hub.hubctl("copies", "back", str(file), input=f"{copies.key}\ny\n")
    assert done.returncode == 0, done.stdout + done.stderr
    assert file.exists() and not new.hub.calls("ssh", "-i")


def test_a_copy_that_was_changed_is_no_copy(copies, new):
    file = copies.macs / TO / "POS copies" / copies.there()[0]
    whole = bytearray(file.read_bytes())
    whole[-40] ^= 1
    file.write_bytes(whole)
    done = new.hub.hubctl("copies", "back", TO, input=f"{copies.key}\ny\n")
    assert done.returncode == 1 and "This copy cannot be used" in done.stderr and "Nothing was changed" in done.stderr
    as_it_was(new)


def test_it_goes_on_when_the_window_closes(copies, new):
    new.hub.a_systemd()
    done = new.hub.hubctl("copies", "back", TO, input=f"{copies.key}\ny\n")
    assert done.returncode == 0, done.stdout + done.stderr
    assert "This computer is pos-hub-mac now" in done.stdout
    assert new.hub.env()["POS_SECRET"] == "aa11"
    assert (new.hub.home / "hubctl.asked").read_text().startswith("copies back ")
    assert not list(new.hub.home.glob("back.*"))


def test_what_the_first_half_fetched_is_the_second_half_s(copies, new):
    """The first half ends when its window is closed, and the other one is still at it."""
    new.hub.a_systemd()
    new.hub.rule("systemd-run", run=f'echo 0 > "{new.hub.home}/hubctl.ended"')  # as if it ended right away
    new.hub.hubctl("copies", "back", TO, input=f"{copies.key}\ny\n")
    (words,) = new.hub.asked("systemd-run")
    (work,) = new.hub.home.glob("back.*")
    assert words.endswith(f" copies back --finish {work}") and (work / "env").exists()


# --- how it stands: for the app, for hubctl status, and in the watch's own log ----------------------------------------


def note_of(hub: Hub) -> dict:
    """What the watch's look leaves for the app about the copies."""
    assert hub.hubctl("watch", "run").returncode == 0
    return json.loads((hub.home / "machine" / "state.json").read_text())["copy"]


def hours_ago(file: Path, hours: float) -> None:
    then = time.time() - hours * 3600
    os.utime(file, (then, then))


def test_the_app_is_told_when_the_last_copy_got_away(copies):
    copies.hub.a_backup("pos-20261224-034100.sql.gz")
    assert note_of(copies.hub) == {"to": 0, "at": None, "old": False}  # nobody asked for copies: no trouble
    copies.set_up()
    said = note_of(copies.hub)
    assert said["to"] == 1 and abs(said["at"] - time.time()) < 60 and said["old"] is False


def test_a_weekend_without_the_mac_is_no_trouble_and_three_days_are(copies):
    copies.hub.a_backup("pos-20261224-034100.sql.gz")
    copies.set_up()
    said = copies.hub.home / "watch.log"
    said.write_text("")
    hours_ago(copies.state / "at" / TO, 71.9)
    assert note_of(copies.hub)["old"] is False
    assert said.read_text() == ""
    hours_ago(copies.state / "at" / TO, 72)
    assert note_of(copies.hub)["old"] is True
    log = said.read_text()
    assert log.count("No copy of this hub has got to another computer for 72 hours: hubctl copies says why.") == 1
    note_of(copies.hub)
    assert said.read_text() == log  # once a day


def test_one_mac_that_has_it_is_enough(copies):
    copies.hub.a_backup("pos-20261224-034100.sql.gz")
    copies.set_up()
    copies.a_mac("ben@office.local")
    copies.hub.hubctl("copies", "to", "ben@office.local")
    hours_ago(copies.state / "at" / TO, 500)
    said = note_of(copies.hub)
    assert said["to"] == 2 and said["old"] is False and abs(said["at"] - time.time()) < 60


def test_one_that_never_got_anywhere_is_trouble_after_as_long(copies):
    copies.hub.a_backup("pos-20261224-034100.sql.gz")
    copies.set_up()
    (copies.state / "at" / TO).unlink()
    assert note_of(copies.hub) == {"to": 1, "at": None, "old": False}
    hours_ago(copies.state / "key", 80)
    assert note_of(copies.hub) == {"to": 1, "at": None, "old": True}


def test_a_hub_whose_source_has_no_copies_is_watched_all_the_same(copies, tmp_path):
    (copies.hub.home / "src").unlink()
    (copies.hub.home / "src").symlink_to(tmp_path)
    copies.hub.a_backup("pos-20261224-034100.sql.gz")
    assert note_of(copies.hub) is None
    done = copies.hub.hubctl("copies")
    assert done.returncode == 1 and "hubctl update" in done.stderr


def test_the_status_says_it_in_a_line(copies):
    def line() -> str:
        said = copies.hub.hubctl("status").stdout
        return next(row for row in said.splitlines() if row.startswith("copies: "))

    assert "none away from this hub" in line()
    copies.set_up()
    assert "the last one went at 20" in line() and "=>" not in line()
    hours_ago(copies.state / "at" / TO, 100)
    assert line().startswith("copies: => the last one went at 20")


def test_an_update_leaves_the_timer_as_this_hubctl_has_it(copies):
    copies.hub.rule("systemctl", has=["is-enabled"], code=1)
    (copies.hub.root / "run/systemd/system").mkdir(parents=True)
    timer = copies.hub.root / "etc/systemd/system/pos-copies.timer"
    by_itself = "watch.off"
    (copies.hub.home / by_itself).touch()

    def updated() -> None:
        done = copies.hub.hubctl("update", "--finish", POS_ON_ITS_OWN="1")
        assert done.returncode == 0, done.stdout + done.stderr

    updated()
    assert not timer.exists()  # nobody asked for copies
    copies.set_up()
    copies.hub.rule("systemctl", has=["is-enabled", "pos-copies.timer"])
    timer.write_text("as an older hubctl wrote it")
    updated()
    assert "OnCalendar=*-*-* *:15:00" in timer.read_text()
