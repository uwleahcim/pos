#!/usr/bin/env python3
"""One program under many names: what stands in, in the tests of the hub's own scripts (tests/hub/rig.py), for
a program that would touch the machine (docker, git, curl, systemctl ...).

Whatever it is called as, it writes the call down (`calls.jsonl` in $POS_RIG) and then does what the first
rule of `rules.json` that fits says: print something, fail, run a line of shell, or hand over to the real
program. With no rule it prints nothing and succeeds, or, for the names in `REAL`, is the real program."""

import json
import os
import re
import subprocess
import sys
from pathlib import Path

REAL = {"stat", "getent", "install", "id", "date", "df", "flock"}  # the real one unless a rule says otherwise


def real(name: str, here: Path) -> str:
    for folder in os.environ.get("PATH", "").split(os.pathsep):
        found = Path(folder) / name
        if folder and Path(folder).resolve() != here and found.is_file() and os.access(found, os.X_OK):
            return str(found)
    raise SystemExit(f"standin: no real {name} on this machine")


def fits(rule: dict, name: str, argv: list[str]) -> bool:
    if rule["prog"] != name:
        return False
    left = iter(argv)
    if not all(any(word == arg for arg in left) for word in rule.get("has", [])):
        return False
    return re.search(rule["like"], " ".join(argv)) is not None if "like" in rule else True


def main() -> int:
    rig = Path(os.environ["POS_RIG"])
    here = Path(sys.argv[0]).parent.resolve()  # the folder of stand-ins, never the link's own target
    name, argv = Path(sys.argv[0]).name, sys.argv[1:]
    rules = json.loads((rig / "rules.json").read_text())
    rule = None
    for candidate in rules:
        if not fits(candidate, name, argv):
            continue
        if "times" in candidate:  # a rule that holds for its first few calls only
            count = rig / f"count-{candidate['id']}"
            seen = int(count.read_text()) if count.exists() else 0
            if seen >= candidate["times"]:
                continue
            count.write_text(str(seen + 1))
        rule = candidate
        break
    rule = rule or {}
    mask = os.umask(0)
    os.umask(mask)
    call = {"prog": name, "argv": argv, "umask": mask, "uid": os.geteuid()}
    if rule.get("stdin"):
        call["stdin"] = sys.stdin.read()
    with (rig / "calls.jsonl").open("a") as log:
        log.write(json.dumps(call) + "\n")
    if "after" in rule:  # runuser, env: what follows the word is run as it stands
        rest = argv[argv.index(rule["after"]) + 1 :]
        if rest and rest[0] == "env":
            rest.pop(0)
        while rest and re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*=.*", rest[0]):  # env's NAME=value words
            key, _, value = rest.pop(0).partition("=")
            os.environ[key] = value
        os.execvp(rest[0], rest)
    if rule.get("out"):
        sys.stdout.write(rule["out"])
        sys.stdout.flush()
    if rule.get("err"):
        sys.stderr.write(rule["err"])
    if "run" in rule:
        done = subprocess.run(["bash", "-c", rule["run"], name, *argv], check=False)
        if done.returncode:
            return done.returncode
    if rule.get("real") or (not rule and name in REAL):
        if rule.get("unowned") or (name == "install" and os.geteuid() != 0):
            # not root (a test on a developer's machine): the owner asked for is written down above, not given
            kept, skip = [], False
            for arg in argv:
                if skip:
                    skip = False
                elif arg in ("-o", "-g"):
                    skip = True
                else:
                    kept.append(arg)
            argv = kept
        os.execv(real(name, here), [name, *argv])
    return int(rule.get("code", 0))


if __name__ == "__main__":
    sys.exit(main())
