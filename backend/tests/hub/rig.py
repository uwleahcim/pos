"""A hub on a table: the real scripts of infra/hub, run under a root of their own (`POS_SYSROOT`) with
stand-ins on PATH (standin.py) for every program that would touch the machine. What a script asked of
Docker, git or systemd is read back from the calls; what it wrote is read from the folder."""

from __future__ import annotations

import ast
import gzip
import json
import marshal
import os
import shutil
import struct
import subprocess
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
HUB = REPO / "infra" / "hub"
STANDIN = Path(__file__).with_name("standin.py")

# Every program of the machine's that the hub's scripts run. Anything else (sed, jq, gzip, date) is the real one.
STOOD_IN = (
    "docker",
    "git",
    "curl",
    "systemctl",
    "runuser",
    "sleep",
    "ssh",
    "ssh-keygen",
    "chown",
    "install",
    "stat",
    "getent",
    "hostname",
    "ufw",
    "apt-get",
    "iptables",
    "sshd",
    "timedatectl",
    "hostnamectl",
    "usermod",
    "logger",
    "chronyc",
    "systemd-detect-virt",
    "date",
    "df",
    "systemd-run",
    "flock",
)

# Docker as it keeps images in containerd's store (what a new install of Docker has): an image is there for as
# long as a name carries it. Each name is a file holding the image's id; a build gives `pos-backend:local`
# to a new image, and the one that had it, if no other name carries it, is no image any more. Every build is
# a new id, also one that made what the last one made: what an image is made of (its layers, its settings) is
# said apart, the id itself unless `build-makes` names what the builds make.
STORE = r"""
store="$POS_RIG/images"
carried() { grep -qrxF -- "$1" "$store"; }
none() { echo "Error response from daemon: No such image: $1" >&2; exit 1; }
made_of() { cat "$POS_RIG/made-of/$1" 2> /dev/null || echo "$1"; }
case "$1" in
  tag)
    if [[ -f "$store/$2" ]]; then id=$(cat "$store/$2"); elif carried "$2"; then id=$2; else none "$2"; fi
    echo "$id" > "$store/$3"
    ;;
  build)
    n=$(($(cat "$POS_RIG/builds" 2> /dev/null || echo 0) + 1))
    echo "$n" > "$POS_RIG/builds"
    if [[ -f "$POS_RIG/build-makes" ]]; then
      mkdir -p "$POS_RIG/made-of"
      cp "$POS_RIG/build-makes" "$POS_RIG/made-of/sha256:built$n"
    fi
    echo "sha256:built$n" > "$store/pos-backend:local"
    ;;
  image)
    name="${*: -1}"
    [[ -f "$store/$name" ]] || none "$name"
    case "$*" in *RootFS*) made_of "$(cat "$store/$name")" ;; *) cat "$store/$name" ;; esac
    ;;
  rmi)
    name="${*: -1}"
    [[ -f "$store/$name" ]] || none "$name"
    rm -f "$store/$name"
    ;;
esac
"""

# A dump as pg_dump ends one: the last line is how a whole one is known.
# (PostgreSQL 16.10 and later put a line of their own after it.)
DUMP = (
    "--\n-- PostgreSQL database dump\n--\n\n\\restrict x7Gq\n\nCREATE TABLE ops (id bigint);\n\n"
    "--\n-- PostgreSQL database dump complete\n--\n\n\\unrestrict x7Gq\n\n"
)


class Hub:
    def __init__(self, tmp: Path) -> None:
        self.root = tmp / "root"
        self.home = self.root / "opt" / "pos"
        self.backups = self.root / "var" / "backups" / "pos"
        self.rig = tmp / "rig"
        self.bin = self.rig / "bin"
        self.bin.mkdir(parents=True)
        for name in STOOD_IN:
            (self.bin / name).symlink_to(STANDIN)
        self.home.mkdir(parents=True)
        (self.home / "src").symlink_to(REPO)
        self.env_file = self.home / ".env"
        self.env_file.write_text("POSTGRES_PASSWORD=0123abcd\nPOS_NODE=hub1\n")
        self.env_file.chmod(0o600)
        for folder in ("usr/local/bin", "etc/systemd/system"):
            (self.root / folder).mkdir(parents=True)
        self._rules: list[dict] = []
        self._ids = 0
        (self.rig / "calls").write_text("")
        # as on a hub that is well: the database gives a whole dump, the API says it is up, the clone is root's
        self.rule("runuser", after="--")
        self.rule("docker", has=["exec", "pg_dump"], out=DUMP)
        self.rule("curl", like=r"127\.0\.0\.1:8000/health", out='{"status":"ok"}')
        self.rule("hostname", out="pos-hub1\n")
        # Docker has its networks (its own, and the services'), each on an interface of the hub
        self.rule("docker", has=["network", "ls"], out="aaa\nbbb\n")
        self.rule("docker", has=["network", "inspect"], like="bridge.name", out="docker0\nbr-0a1b2c3d4e5f\n")

    # --- what the stand-ins do ---------------------------------------------------------------------------

    def rule(self, prog: str, **what) -> None:
        """A rule for a stand-in; the one given last is tried first."""
        self._ids += 1
        self._rules.insert(0, {"prog": prog, "id": self._ids, **what})
        (self.rig / "rules").write_bytes(marshal.dumps(self._rules, 4))

    def calls(self, prog: str | None = None, *has: str) -> list[dict]:
        """What was asked of the stand-ins, in order: all of it, one program's, or its calls with these words."""
        # whole lines only: with a script still at work the last one may be half written
        written = (self.rig / "calls").read_text().rpartition("\n")[0]
        calls = [ast.literal_eval(line) for line in written.split("\n") if line]
        return [c for c in calls if (prog is None or c["prog"] == prog) and all(word in c["argv"] for word in has)]

    def asked(self, prog: str | None = None, *has: str) -> list[str]:
        """The same, each call as one line."""
        return [" ".join([c["prog"], *c["argv"]]) for c in self.calls(prog, *has)]

    def forget(self) -> None:
        (self.rig / "calls").write_text("")

    # --- running a script --------------------------------------------------------------------------------

    def environ(self, **more: str) -> dict[str, str]:
        return {
            "PATH": f"{self.bin}{os.pathsep}{os.environ['PATH']}",
            "POS_SYSROOT": str(self.root),
            "POS_RIG": str(self.rig),
            "HOME": str(self.rig),
            "LC_ALL": "C",
            **more,
        }

    def run(self, script: str, *args: str, input: str | None = None, **env: str) -> subprocess.CompletedProcess:  # noqa: A002
        return subprocess.run(
            ["bash", str(HUB / script), *args],
            env=self.environ(**env),
            input=input if input is not None else "",
            capture_output=True,
            text=True,
            timeout=60,
            check=False,
        )

    def hubctl(self, *args: str, input: str | None = None, **env: str) -> subprocess.CompletedProcess:  # noqa: A002
        return self.run("hubctl", *args, input=input, **env)

    # --- the hub's own files ---------------------------------------------------------------------------------

    def env(self) -> dict[str, str]:
        """/opt/pos/.env as it is written, line by line (the raw text after the `=`)."""
        lines = [line for line in self.env_file.read_text().splitlines() if "=" in line]
        return dict(line.split("=", 1) for line in lines)

    def as_compose_reads(self, service: str, name: str) -> str:
        """A value of the hub's services as Docker Compose itself takes it from /opt/pos/.env and the hub's own
        compose file: what the container would get. (The real Compose; it needs no Docker running.)"""
        done = subprocess.run(
            [REAL_DOCKER, "compose", "--project-directory", str(self.home), "-f", str(HUB / "docker-compose.yml")]
            + ["--profile", "pbx", "config", "--format", "json"],
            capture_output=True,
            text=True,
            check=True,
            env={"PATH": os.environ["PATH"], "HOME": str(self.rig)},
        )
        # in what `config` prints, a $ of a value is written $$
        return json.loads(done.stdout)["services"][service]["environment"][name].replace("$$", "$")

    def a_pbx(self) -> None:
        """A PBX that takes the hub's key and lets it open the tunnel and nothing else, and an API that has
        reached it."""
        self.rule("ssh-keygen", run='f="${@: -1}"; echo PRIVATE > "$f"; echo "ssh-ed25519 AAAA pos-hub" > "$f.pub"')
        # (it leaves its host key where it is told to, as ssh does of a host it meets)
        knows = (
            'for a in "$@"; do case "$a" in UserKnownHostsFile=*) echo "pbx ssh-ed25519 A" >> "${a#*=}" ;; esac; done'
        )
        self.rule("ssh", out="pos-tunnel-only\n", run=knows)
        self.rule("curl", like=r"127\.0\.0\.1:8000/phones/status", out='{"connected": true}')

    def a_systemd(self) -> None:
        """A machine that systemd runs, as far as a service made on the spot goes (`systemd-run`): it gets the
        environment it is handed and no other, writes where it is told to, and runs on when whoever started it is
        gone."""
        (self.root / "run/systemd/system").mkdir(parents=True)
        self.rule("sleep", run="/usr/bin/env -u POS_RIG /bin/sleep 0.05")
        self.rule("systemctl", has=["is-active", "pos-hubctl.service"], run='[[ -e "$POS_RIG/unit" ]]')
        self.rule(
            "systemd-run",
            run=r"""
            given=() out=/dev/null
            while [[ "$1" == -* ]]; do
              case "$1" in
                -E) given+=("$2"); shift ;;
                -p) [[ "$2" != StandardOutput=append:* ]] || out=${2#*append:}; shift ;;
              esac
              shift
            done
            : > "$POS_RIG/unit"
            {
              setsid env -i "PATH=$PATH" "POS_RIG=$POS_RIG" LC_ALL=C "${given[@]}" "$@" >> "$out" 2>&1 < /dev/null &
              echo $! > "$POS_RIG/unit.pid"
              wait $!
              rm -f "$POS_RIG/unit"
            } > /dev/null 2>&1 < /dev/null &
            while [[ ! -s "$POS_RIG/unit.pid" ]]; do :; done
            """,
        )

    def a_docker_that_forgets(self, **images: str) -> None:
        """Docker with the newer image store (`STORE`), holding these images: `local="sha256:a"` is
        `pos-backend:local`. An id that no name carries any more names nothing there: "No such image"."""
        store = self.rig / "images"
        store.mkdir()
        for name, image in images.items():
            (store / f"pos-backend:{name}").write_text(image + "\n")
        for words in (["tag"], ["build"], ["image", "inspect"], ["rmi"]):
            self.rule("docker", has=words, run=STORE)

    def the_build_makes(self, image: str) -> None:
        """On that Docker, a build from now on makes what this image is made of: under a new id all the same."""
        (self.rig / "build-makes").write_text(image + "\n")

    def images(self) -> dict[str, str]:
        """The images that Docker has: each name, and the id it carries."""
        return {file.name: file.read_text().strip() for file in sorted((self.rig / "images").iterdir())}

    def open_by_default(self, *more: Path) -> None:
        """A machine that makes a new file readable by everybody whatever the umask says: its folders carry a
        default ACL (`setfacl -d`), which a new file takes its mode from, and a new folder hands on. The umask
        counts for nothing there, so a secret is only its owner's when its mode is said. `more`: folders of
        another computer that does so."""
        # the ACL as the kernel keeps it: version 2, then who (owner, group, others), what they may, and no id
        may = {1: 0o7, 4: 0o5, 32: 0o5}
        acl = struct.pack("<I", 2) + b"".join(struct.pack("<HHI", who, what, 0xFFFFFFFF) for who, what in may.items())
        (self.root / "var" / "backups").mkdir(parents=True, exist_ok=True)
        folders = [path for path in self.root.rglob("*") if path.is_dir() and not path.is_symlink()]
        for folder in [self.root, *folders, *more]:
            os.setxattr(folder, "system.posix_acl_default", acl)
        probe = self.home / "probe"
        subprocess.run(["bash", "-c", 'umask 077; : > "$1"', "probe", str(probe)], check=True)
        assert mode(probe) == "0o644", "the file system the tests run on keeps no ACLs: this cannot be tried here"
        probe.unlink()

    def backup_files(self) -> list[Path]:
        return sorted(self.backups.glob("*")) if self.backups.exists() else []

    def a_backup(self, name: str, text: str = DUMP, *, days_old: float = 0) -> Path:
        """A backup as an earlier night left it."""
        self.backups.mkdir(parents=True, exist_ok=True)
        file = self.backups / name
        file.write_bytes(gzip.compress(text.encode()))
        if days_old:
            then = file.stat().st_mtime - days_old * 86400
            os.utime(file, (then, then))
        return file


def mode(path: Path) -> str:
    return oct(path.stat().st_mode & 0o7777)


def read_gz(path: Path) -> str:
    return gzip.decompress(path.read_bytes()).decode()


REAL_DOCKER = shutil.which("docker")
