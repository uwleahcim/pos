"""A hub on a table: the real scripts of infra/hub, run under a root of their own (`POS_SYSROOT`) with
stand-ins on PATH (standin.py) for every program that would touch the machine. What a script asked of
Docker, git or systemd is read back from the calls; what it wrote is read from the folder."""

from __future__ import annotations

import gzip
import json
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
    "date",
)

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
        (self.rig / "calls.jsonl").write_text("")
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
        (self.rig / "rules.json").write_text(json.dumps(self._rules))

    def calls(self, prog: str | None = None, *has: str) -> list[dict]:
        """What was asked of the stand-ins, in order: all of it, one program's, or its calls with these words."""
        calls = [json.loads(line) for line in (self.rig / "calls.jsonl").read_text().splitlines()]
        return [c for c in calls if (prog is None or c["prog"] == prog) and all(word in c["argv"] for word in has)]

    def asked(self, prog: str | None = None, *has: str) -> list[str]:
        """The same, each call as one line."""
        return [" ".join([c["prog"], *c["argv"]]) for c in self.calls(prog, *has)]

    def forget(self) -> None:
        (self.rig / "calls.jsonl").write_text("")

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

    def open_by_default(self) -> None:
        """A machine that makes a new file readable by everybody whatever the umask says: its folders carry a
        default ACL (`setfacl -d`), which a new file takes its mode from, and a new folder hands on. The umask
        counts for nothing there, so a secret is only its owner's when its mode is said."""
        # the ACL as the kernel keeps it: version 2, then who (owner, group, others), what they may, and no id
        may = {1: 0o7, 4: 0o5, 32: 0o5}
        acl = struct.pack("<I", 2) + b"".join(struct.pack("<HHI", who, what, 0xFFFFFFFF) for who, what in may.items())
        (self.root / "var" / "backups").mkdir(parents=True, exist_ok=True)
        folders = [path for path in self.root.rglob("*") if path.is_dir() and not path.is_symlink()]
        for folder in [self.root, *folders]:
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
