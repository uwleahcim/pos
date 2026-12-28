"""What a push to main need not run again (.github/workflows/ci.yml, the job `changes`).

    python3 .github/tested.py

A pull request is tested as it would be merged: on main's files with its own put in. When nothing else came to
main before the merge, the push that follows holds those very files, and running the tests on them once more
says nothing new: 100 of the 170 merges of December 2026 up to the 27th, at some 70 minutes each.

So a pull request's run writes down the name git has for the files it tests (an artifact, `tree-<name>`, kept
three days), and a push to main asks here whether one that ended green was on its own files. A part that ran
there and passed is left out (`backend=false`, `app=false` in the job's answer). A part the pull request did not
touch, and so did not run, runs: main is where it is tried.

Three days and no longer, because files alone do not say how a test ends: the calendar moves, and so does the
newest Flutter of the line.

Whatever cannot be found out leaves nothing out: everything runs, as it always did. So this never ends red.

Nothing but Python's own library: the job installs nothing to run this (backend/tests/hub/test_tested_already.py
tries it).
"""

from __future__ import annotations

import json
import os
import re
import subprocess
import urllib.request
from typing import Any

PARTS = ("backend", "app")
"""What is left out when it was tested. The hub's image and the APK are always made: main keeps what comes out of
them (the image's layers for the next build, the APK to install)."""


def asked(path: str) -> Any:
    """GitHub's answer about this repository's workflows."""
    where = f"{os.environ['GITHUB_API_URL']}/repos/{os.environ['GITHUB_REPOSITORY']}/actions/{path}"
    request = urllib.request.Request(where, headers={"Authorization": f"Bearer {os.environ['GITHUB_TOKEN']}"})
    with urllib.request.urlopen(request, timeout=10) as answer:
        return json.load(answer)


def passed(jobs: list[dict[str, Any]], part: str) -> bool:
    """Whether every job of this part ran and passed: `backend (1)`, `backend (2)`, and so on. A part that was
    left out is one job, `backend`, that was skipped."""
    ends = [job["conclusion"] for job in jobs if re.fullmatch(rf"{part}( \(\d+\))?", job["name"])]
    return bool(ends) and all(end == "success" for end in ends)


def tested(tree: str) -> dict[str, int]:
    """The parts that passed on these very files in a pull request of this repository, each with its run."""
    found: dict[str, int] = {}
    for note in asked(f"artifacts?name=tree-{tree}&per_page=100")["artifacts"]:
        its = note["workflow_run"]
        if its["head_repository_id"] != its["repository_id"]:
            continue  # somebody's copy of this repository, with a workflow of their own
        run = asked(f"runs/{its['id']}")
        if (run["event"], run["conclusion"]) != ("pull_request", "success"):
            continue
        if run["path"].partition("@")[0] != ".github/workflows/ci.yml":
            continue
        jobs = asked(f"runs/{its['id']}/jobs?per_page=100")["jobs"]
        for part in PARTS:
            if passed(jobs, part):
                found.setdefault(part, its["id"])
    return found


def main() -> None:
    tree = subprocess.run(["git", "rev-parse", "HEAD^{tree}"], capture_output=True, text=True, check=True)
    try:
        found = tested(tree.stdout.strip())
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as err:
        print(f"Whether these files were tested could not be found out ({err!r}): everything runs.")
        return
    with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as output:
        for part, run in found.items():
            print(f"{part}=false", file=output)
            print(f"{part}: passed on these very files in /{os.environ['GITHUB_REPOSITORY']}/actions/runs/{run}")
    for part in PARTS:
        if part not in found:
            print(f"{part}: not tested on these files, so it runs")


if __name__ == "__main__":
    main()
