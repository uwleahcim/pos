"""The workflows GitHub runs for this repository (.github/workflows): the token they are handed, and the
actions they run, which are other people's code with that token in hand."""

from __future__ import annotations

import re

import pytest
import yaml

from .rig import REPO

WORKFLOWS = sorted((REPO / ".github" / "workflows").glob("*.yml"))


@pytest.mark.parametrize("path", WORKFLOWS, ids=lambda path: path.name)
def test_every_action_is_named_by_its_commit(path):
    """A release's name (v5) can be moved to other code by whoever holds the action's repository, or takes
    it over; a commit cannot. The release stays beside it as a comment, for whoever moves to a newer one."""
    used = re.findall(r"^\s*(?:- )?uses:\s*(\S+)(.*)$", path.read_text(), flags=re.M)
    assert used, "a workflow with no action at all?"
    for action, rest in used:
        assert re.fullmatch(r"[\w.-]+/[\w./-]+@[0-9a-f]{40}", action), f"{path.name}: {action} is not a commit"
        assert re.fullmatch(r"\s+# v\d[\w.]*", rest), f"{path.name}: {action} does not say which release it is"


@pytest.mark.parametrize("path", WORKFLOWS, ids=lambda path: path.name)
def test_the_token_reads_the_repository_and_does_nothing_else(path):
    """Without the line, a job's token is whatever the repository's settings say, which may be: write
    everything."""
    told = yaml.safe_load(path.read_text())
    assert told["permissions"] == {"contents": "read"}
    for name, job in told["jobs"].items():
        assert "permissions" not in job, f"{path.name}: the job {name} asks for more than the workflow has"


@pytest.mark.parametrize("path", WORKFLOWS, ids=lambda path: path.name)
def test_nothing_a_stranger_wrote_is_pasted_into_a_script(path):
    """A branch's name or a pull request's title put into a `run:` line with ${{ }} is run as part of the
    script. What a step needs of them it takes from its environment."""
    told = yaml.safe_load(path.read_text())
    for job in told["jobs"].values():
        for step in job.get("steps", []):
            script = step.get("run", "")
            for said in re.findall(r"\$\{\{(.*?)\}\}", script):
                its_own = re.fullmatch(r"\s*(matrix|env|runner|steps)\.[\w.-]+\s*", said)
                assert its_own, f"{path.name}: {said.strip()} in a script"
