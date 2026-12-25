"""What the `packages` job of the audit makes of pip-audit's answer about one lock (.github/workflows/audit.yml).

    python3 .github/pip_audit.py backend/requirements.lock answer.json

pip-audit ends the same way for a flaw it found and for an answer it could not get, and it knows one way
of passing a flaw over: for ever. So its answer is written down (`-f json`) and read here.

Red, each with what to do about it:

- a flaw nobody has read: one that a version mends (move the lock), and one that no version mends yet
  (read what it is: if the hub can run with it, it goes in .github/pip-audit.toml with the reason and the day);
- a flaw passed over there that a version mends by now: the lock can move, and the finding comes out;
- an answer that is not about every package of the lock at the version locked. (A package the lock holds
  for some machines only, `colorama==0.4.6 ; sys_platform == 'win32'`, is asked about where it applies:
  pip-audit leaves it out elsewhere, and says so of none it could not ask about.)

Not red: a flaw that no version mends yet and that is passed over in .github/pip-audit.toml. It is said
each time, with its reason.

Nothing but Python's own library: the job installs nothing to run this (backend/tests/hub/test_workflows.py
tries it).
"""

from __future__ import annotations

import json
import re
import sys
import tomllib
from pathlib import Path
from typing import Any

PASSED_OVER = ".github/pip-audit.toml"


def one_name(package: str) -> str:
    """`Pillow`, `pillow`; `typing_extensions`, `typing-extensions`: one package, however it is written."""
    return re.sub(r"[-_.]+", "-", package).lower()


def locked(lock: str) -> dict[str, tuple[str, bool]]:
    """Every package of a lock `backend/lock.sh` wrote: the version it is held at, and whether it is held for
    every machine (no `; sys_platform == ...` after the version)."""
    lines = re.findall(r"^([A-Za-z0-9][\w.-]*)==([^\s;]+)( ;)?", lock, flags=re.M)
    return {one_name(name): (version, not marked) for name, version, marked in lines}


def judged(lock: str, answer: dict[str, Any], passed_over: list[dict[str, str]]) -> tuple[list[str], list[str]]:
    """What turns the job red, and what is passed over and said."""
    red: list[str] = []
    said: list[str] = []
    packages = answer.get("dependencies", [])
    answered = {one_name(package["name"]): package.get("version") for package in packages if "vulns" in package}
    for package in packages:
        if "vulns" not in package:
            why = package.get("skip_reason", "it does not say why")
            red.append(f"{one_name(package['name'])}: pip-audit gave no answer about it ({why}).")
    for name, (version, everywhere) in sorted(locked(lock).items()):
        left_out = name not in answered
        if (left_out and everywhere) or (not left_out and answered[name] != version):
            red.append(f"{name} {version}: pip-audit gave no answer about it. Run the job again; nothing is known.")
    for package in answer.get("dependencies", []):
        for flaw in package.get("vulns", []):
            name, known_as = one_name(package["name"]), {flaw["id"], *flaw.get("aliases", [])}
            which = f"{name} {package['version']}: {flaw['id']}"
            mended_in = ", ".join(flaw.get("fix_versions", []))
            rule = next(
                (r for r in passed_over if r["vulnerability"] in known_as and one_name(r["package"]) == name), None
            )
            if rule and not mended_in:
                said.append(f"{which}, which no version mends yet, is passed over. {rule['reason']}")
            elif rule:
                red.append(
                    f"{which} is passed over in {PASSED_OVER}, and {mended_in} mends it now: "
                    "`backend/lock.sh --upgrade`, and the finding comes out of there."
                )
            elif mended_in:
                red.append(f"{which}, mended in {mended_in}: `backend/lock.sh --upgrade`.")
            else:
                red.append(
                    f"{which}, which no version mends yet. Read what it is: if the hub can run with it, it goes "
                    f"in {PASSED_OVER} with the reason and the day."
                )
    return red, said


def main(lock: str, answer: str) -> int:
    passed_over = tomllib.loads(Path(__file__).with_name("pip-audit.toml").read_text()).get("ignore", [])
    red, said = judged(Path(lock).read_text(), json.loads(Path(answer).read_text()), passed_over)
    for line in said:
        print(f"Passed over: {line}")
    for line in red:
        print(f"RED: {line}")
    if not red:
        print(f"{Path(lock).name}: {len(locked(Path(lock).read_text()))} packages, nothing to do.")
    return 1 if red else 0


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:]))
