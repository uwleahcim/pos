"""A push to main does not run again what the pull request ran on the very same files (.github/tested.py, the
job `changes` of .github/workflows/ci.yml)."""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import threading
from collections.abc import Iterator
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from typing import Any

import pytest
import yaml

from .rig import REPO

SCRIPT = REPO / ".github" / "tested.py"
HERE = 1433  # this repository's number at GitHub
CI = yaml.safe_load((REPO / ".github" / "workflows" / "ci.yml").read_text())


def job(name: str, conclusion: str | None = "success") -> dict[str, Any]:
    return {"name": name, "conclusion": conclusion}


BACKEND = [job(f"backend ({n})") for n in range(1, 5)]
APP = [job(f"app ({n})") for n in range(1, 7)]


class GitHub:
    """GitHub's answers to the three questions the script asks: which runs wrote the tree's name down, how such a
    run ended, and how each of its jobs did."""

    def __init__(self) -> None:
        self.noted: list[dict[str, Any]] = []
        self.runs: dict[int, dict[str, Any]] = {}
        self.jobs: dict[int, list[dict[str, Any]]] = {}
        self.asked: list[str] = []
        self.tokens: set[str | None] = set()
        self.broken = False

    def ran(self, tree: str, *jobs: dict[str, Any], of: int = HERE, **run: Any) -> None:
        """A run of the tests on `tree`."""
        number = len(self.runs) + 1
        where = {"id": number, "repository_id": HERE, "head_repository_id": of}
        self.noted.append({"name": f"tree-{tree}", "workflow_run": where})
        self.runs[number] = {
            "conclusion": "success",
            "event": "pull_request",
            "path": ".github/workflows/ci.yml",
            **run,
        }
        self.jobs[number] = [job("changes"), *jobs]

    def answer(self, path: str) -> object | None:
        self.asked.append(path)
        path, _, query = path.partition("?")
        if path == "/repos/o/r/actions/artifacts":
            name = re.search(r"name=([\w-]+)", query)
            return {"artifacts": [noted for noted in self.noted if name and noted["name"] == name[1]]}
        if found := re.fullmatch(r"/repos/o/r/actions/runs/(\d+)(/jobs)?", path):
            number = int(found[1])
            return {"jobs": self.jobs[number]} if found[2] else self.runs[number]
        return None


@pytest.fixture
def github() -> Iterator[tuple[GitHub, str]]:
    hub = GitHub()

    class Answers(BaseHTTPRequestHandler):
        def do_GET(self) -> None:
            hub.tokens.add(self.headers.get("authorization"))
            said = None if hub.broken else hub.answer(self.path)
            self.send_response(200 if said is not None else 500)
            self.end_headers()
            self.wfile.write(json.dumps(said).encode())

        def log_message(self, *_: object) -> None:
            pass

    server = HTTPServer(("127.0.0.1", 0), Answers)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    yield hub, f"http://127.0.0.1:{server.server_port}"
    server.shutdown()
    server.server_close()


@pytest.fixture
def clone(tmp_path: Path) -> Path:
    """What a job has checked out: one commit."""
    folder = tmp_path / "clone"
    folder.mkdir()
    (folder / "file").write_text("as merged\n")
    git = ["git", "-c", "user.name=t", "-c", "user.email=t@t", "-c", "init.defaultBranch=main"]
    subprocess.run([*git, "init", "-q"], cwd=folder, check=True)
    subprocess.run([*git, "add", "-A"], cwd=folder, check=True)
    subprocess.run([*git, "commit", "-qm", "one"], cwd=folder, check=True)
    return folder


def tree_of(clone: Path) -> str:
    said = subprocess.run(["git", "rev-parse", "HEAD^{tree}"], cwd=clone, capture_output=True, text=True, check=True)
    return said.stdout.strip()


def told(clone: Path, api: str) -> tuple[set[str], str]:
    """What the script tells the workflow to leave out, and what it says in the log."""
    output = clone.parent / "output"
    output.write_text("")
    env = {
        "PATH": os.environ["PATH"],
        "GITHUB_API_URL": api,
        "GITHUB_REPOSITORY": "o/r",
        "GITHUB_OUTPUT": str(output),
        "GITHUB_TOKEN": "read-only",
    }
    ran = subprocess.run([sys.executable, str(SCRIPT)], cwd=clone, env=env, capture_output=True, text=True, timeout=30)
    assert ran.returncode == 0, ran.stderr
    lines = output.read_text().splitlines()
    assert all(line.endswith("=false") for line in lines), "it only ever leaves something out"
    return {line.removesuffix("=false") for line in lines}, ran.stdout


def test_what_the_pull_request_ran_on_the_same_files_is_not_run_again(github, clone):
    hub, api = github
    hub.ran(tree_of(clone), *BACKEND, *APP, job("hub"), job("android", "skipped"))
    left_out, said = told(clone, api)
    assert left_out == {"backend", "app"}
    assert "/actions/runs/1" in said, "the log says which run it goes by"
    assert hub.tokens == {"Bearer read-only"}


def test_what_the_pull_request_had_left_out_runs(github, clone):
    """A pull request runs what it touches. Main is where the rest is tried."""
    hub, api = github
    hub.ran(tree_of(clone), *BACKEND, job("app", "skipped"))
    assert told(clone, api)[0] == {"backend"}


def test_two_pull_requests_on_the_same_files_are_taken_together(github, clone):
    hub, api = github
    hub.ran(tree_of(clone), *BACKEND, job("app", "skipped"))
    hub.ran(tree_of(clone), job("backend", "skipped"), *APP)
    assert told(clone, api)[0] == {"backend", "app"}


def test_other_files_are_run_whole(github, clone):
    """Main had moved since the pull request was tested: what came out of the merge was tried by nobody."""
    hub, api = github
    hub.ran("0" * 40, *BACKEND, *APP)
    assert told(clone, api)[0] == set()


@pytest.mark.parametrize(
    "run",
    [
        {"conclusion": "failure"},
        {"conclusion": "cancelled"},
        {"conclusion": None},
        {"event": "push"},
        {"path": ".github/workflows/audit.yml"},
        {"of": 99},
    ],
    ids=["red", "cancelled", "at work", "not a pull request's", "another workflow", "a stranger's copy"],
)
def test_only_a_green_run_of_this_repository_s_own_counts(github, clone, run):
    hub, api = github
    hub.ran(tree_of(clone), *BACKEND, *APP, **run)
    assert told(clone, api)[0] == set()


def test_a_part_that_did_not_end_well_runs_again(github, clone):
    """(A run is green with a part in it that was cancelled and then let be.)"""
    hub, api = github
    hub.ran(tree_of(clone), *BACKEND[:-1], job("backend (4)", "cancelled"), *APP)
    assert told(clone, api)[0] == {"app"}


def test_a_github_that_does_not_answer_costs_a_run_and_nothing_else(github, clone):
    hub, api = github
    hub.ran(tree_of(clone), *BACKEND, *APP)
    hub.broken = True
    left_out, said = told(clone, api)
    assert left_out == set() and "everything runs" in said
    assert told(clone, "http://127.0.0.1:1")[0] == set()


def test_the_workflow_asks_and_goes_by_the_answer():
    """The pull request writes down which files it was run on, main asks, and a job that was told nothing runs."""
    changes = CI["jobs"]["changes"]
    steps = changes["steps"]
    noted = next(step for step in steps if str(step.get("uses", "")).startswith("actions/upload-artifact@"))
    assert noted["if"] == "github.event_name == 'pull_request'"
    assert noted["continue-on-error"] is True, "a note that could not be written fails nobody's pull request"
    assert noted["with"]["name"] == "tree-${{ steps.tree.outputs.tree }}"
    tree = next(step for step in steps if step.get("id") == "tree")
    assert "git rev-parse 'HEAD^{tree}'" in tree["run"]
    asked = next(step for step in steps if step.get("run") == "python3 .github/tested.py")
    assert asked["if"] == "github.event_name == 'push'"
    assert asked["env"] == {"GITHUB_TOKEN": "${{ github.token }}"}
    for part in ("backend", "app"):
        said = changes["outputs"][part]
        assert f"steps.{asked['id']}.outputs.{part}" in said and f"steps.diff.outputs.{part}" in said
    for name in ("hub", "android"):
        assert asked["id"] not in changes["outputs"][name], f"main always runs {name}: it keeps what that makes"
    for name in ("backend", "hub", "app", "android"):
        assert CI["jobs"][name]["needs"] == "changes"
        assert CI["jobs"][name]["if"] == f"${{{{ !cancelled() && needs.changes.outputs.{name} != 'false' }}}}"
    assert changes["if"] == "github.event_name != 'workflow_dispatch'", "asked for by hand, everything runs"
    touched = next(step for step in steps if step.get("id") == "diff")
    of_backend = re.search(r"check backend '(.*)'", touched["run"])
    assert of_backend and re.search(of_backend[1], ".github/tested.py"), "a change to the script is tried here"
