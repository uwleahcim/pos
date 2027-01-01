#!/usr/bin/env -S python3 -S -E
"""One program under many names: what stands in, in the tests of the hub's own scripts (tests/hub/rig.py), for
a program that would touch the machine (docker, git, curl, systemctl ...).

Whatever it is called as, it writes the call down (`calls` in $POS_RIG) and then does what the first rule of
`rules` that fits says: print something, fail, run a line of shell, or hand over to the real program. With no
rule it prints nothing and succeeds, or, for the names in `REAL`, is the real program.

A test starts it some fifty times, so it imports what every one of them needs and no more: with json, pathlib,
re and subprocess it took three times as long to start, which was half of what these tests took."""

import marshal
import os
import sys

REAL = {"stat", "getent", "install", "id", "date", "df", "flock"}  # the real one unless a rule says otherwise


def real(name: str, here: str) -> str:
    for folder in os.environ.get("PATH", "").split(os.pathsep):
        found = os.path.join(folder, name)
        if folder and os.path.realpath(folder) != here and os.path.isfile(found) and os.access(found, os.X_OK):
            return found
    raise SystemExit(f"standin: no real {name} on this machine")


def fits(rule: dict, name: str, argv: list[str]) -> bool:
    if rule["prog"] != name:
        return False
    left = iter(argv)
    if not all(any(word == arg for arg in left) for word in rule.get("has", [])):
        return False
    if "like" not in rule:
        return True
    import re

    return re.search(rule["like"], " ".join(argv)) is not None


def shell(line: str, name: str, argv: list[str]) -> int:
    """Runs it as a program of its own, which a lock that this one was started with is nothing to."""
    import signal

    child = os.fork()
    if not child:
        os.closerange(3, 256)
        signal.signal(signal.SIGPIPE, signal.SIG_DFL)  # (Python goes without it, and hands that on)
        os.execvp("bash", ["bash", "-c", line, name, *argv])
    return os.waitstatus_to_exitcode(os.waitpid(child, 0)[1])


def main() -> int:
    rig = os.environ["POS_RIG"]
    here = os.path.realpath(os.path.dirname(sys.argv[0]))  # the folder of stand-ins, never the link's own target
    name, argv = os.path.basename(sys.argv[0]), sys.argv[1:]
    with open(f"{rig}/rules", "rb") as written:
        rules = marshal.load(written)
    rule = {}
    for candidate in rules:
        if not fits(candidate, name, argv):
            continue
        if "times" in candidate:  # a rule that holds for its first few calls only
            count = f"{rig}/count-{candidate['id']}"
            seen = os.path.getsize(count) if os.path.exists(count) else 0
            if seen >= candidate["times"]:
                continue
            with open(count, "a") as counted:
                counted.write(".")
        rule = candidate
        break
    mask = os.umask(0)
    os.umask(mask)
    call = {"prog": name, "argv": argv, "umask": mask, "uid": os.geteuid()}
    if rule.get("stdin"):
        call["stdin"] = sys.stdin.read()
    with open(f"{rig}/calls", "ab", buffering=0) as calls:
        calls.write(f"{call!r}\n".encode())
    if "after" in rule:  # runuser, env: what follows the word is run as it stands
        rest = argv[argv.index(rule["after"]) + 1 :]
        if rest and rest[0] == "env":
            rest.pop(0)
        while rest and rest[0].partition("=")[0].isidentifier() and "=" in rest[0]:  # env's NAME=value words
            key, _, value = rest.pop(0).partition("=")
            os.environ[key] = value
        os.execvp(rest[0], rest)
    if rule.get("out"):
        sys.stdout.write(rule["out"])
        sys.stdout.flush()
    if rule.get("err"):
        sys.stderr.write(rule["err"])
        sys.stderr.flush()
    if "run" in rule:
        code = shell(rule["run"], name, argv)
        if code:
            return code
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
