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


def scripts(path) -> list[tuple[str, str]]:
    """Every script a workflow runs, with the job it is a step of."""
    told = yaml.safe_load(path.read_text())
    return [(name, step["run"]) for name, job in told["jobs"].items() for step in job.get("steps", []) if "run" in step]


@pytest.mark.parametrize("path", WORKFLOWS, ids=lambda path: path.name)
def test_no_program_is_fetched_and_run_unchecked(path):
    """A program a step downloads is other people's code with the job's token in reach, as an action is. None
    is piped into a shell, and a file fetched is checked against a checksum written here, in the step that
    fetches it, before anything opens it. (An answer thrown away, `-o /dev/null`, is no file.)"""
    for job, script in scripts(path):
        piped = re.search(r"\b(curl|wget)\b[^\n]*\|\s*(sudo\s+)?(ba|z)?sh\b", script)
        assert not piped, f"{path.name}: {job} runs a download as it comes"
        fetched = re.search(r"\b(curl\b[^\n]*\s-\w*o\s+(?!/dev/null)|wget\b)", script)
        if fetched:
            checked = script.find("sha256sum -c", fetched.end())
            assert checked > 0, f"{path.name}: {job} fetches a file and checks it against nothing"
            for opener in ("tar ", "unzip ", "chmod ", "dpkg ", "install "):
                opened = script.find(opener)
                assert opened < 0 or opened > checked, f"{path.name}: {job} opens what it fetched before checking it"


FETCH = "curl -fsSL -o /tmp/t.tar.gz https://example.io/t.tar.gz"
CHECK = "echo 'ab  /tmp/t.tar.gz' | sha256sum -c -"
OPEN = "tar -xzf /tmp/t.tar.gz -C /tmp t"


def test_the_reading_of_a_fetch_knows_one_when_it_sees_one(tmp_path):
    """The test above, tried on steps written wrong and right: it must not pass for want of seeing."""

    def tried(*lines: str) -> None:
        path = tmp_path / "w.yml"
        path.write_text(yaml.safe_dump({"jobs": {"j": {"steps": [{"run": "\n".join(lines)}]}}}))
        test_no_program_is_fetched_and_run_unchecked(path)

    for wrong in (
        ["curl -sSfL https://get.example.io/tool | sudo sh -s -- -b /usr/local/bin"],
        ["wget -qO- https://get.example.io/tool | bash"],
        [FETCH, OPEN],
        [FETCH, OPEN, CHECK],
    ):
        with pytest.raises(AssertionError):
            tried(*wrong)
    tried(FETCH, CHECK, OPEN)
    tried("curl -fsS http://127.0.0.1:8000/health")
    tried("test \"$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:8090/x)\" = 404")


def test_the_image_is_scanned_as_a_hub_would_build_it_today():
    """The `image` job of the audit: the image is built with no layer kept from an earlier day, the scanner is
    one version by its checksum, and the scan is red for a high or critical flaw that has a fix. A change to
    what the image is built from, or to what the scan passes over, asks again."""
    told = yaml.safe_load((REPO / ".github" / "workflows" / "audit.yml").read_text())
    job = told["jobs"]["image"]
    assert re.fullmatch(r"\d+\.\d+\.\d+", told["env"]["GRYPE_VERSION"])
    assert re.fullmatch(r"[0-9a-f]{64}", told["env"]["GRYPE_SHA256"])
    built, fetched, scanned = (step["run"] for step in job["steps"] if "run" in step)
    assert re.search(r"docker build --no-cache -t (\S+) backend\b", built)
    image = re.search(r"-t (\S+)", built).group(1)
    assert "v${GRYPE_VERSION}/grype_${GRYPE_VERSION}_linux_amd64.tar.gz" in fetched
    assert '"${GRYPE_SHA256}  ' in fetched
    assert f"docker:{image} " in scanned and "--only-fixed" in scanned and "--fail-on high" in scanned
    passed_over = re.search(r"--config (\S+)", scanned).group(1)
    assert (REPO / passed_over).is_file()
    # (`on` is YAML's word for true, which is how the reader gives it back)
    on = told[True]
    for event in ("push", "pull_request"):
        assert {"backend/Dockerfile", passed_over, ".github/workflows/audit.yml"} <= set(on[event]["paths"])
    assert on["schedule"], "and every week, whatever changed"


def test_the_app_s_packages_are_asked_about_by_a_scanner_that_is_tried_first():
    """The `app-packages` job of the audit (the audit of 2026-12-10, third pass, 3): the packages the app is
    built from were asked of no advisory database. The scanner is the image's, one version by its checksum
    for both jobs. It is first shown a lock with a package that has a known flaw and must find one, so that
    a scanner which reads no `pubspec.lock` any more does not call the app's lock clean for ever. Then the
    app's own lock, red for a high or critical flaw that has a fix. A change to the lock asks again. The
    job is not called `app`: ci has a job of that name."""
    told = yaml.safe_load((REPO / ".github" / "workflows" / "audit.yml").read_text())
    for name in ("image", "app-packages"):
        assert not {"GRYPE_VERSION", "GRYPE_SHA256"} & set(told["jobs"][name].get("env", {})), "one pin for both"
    job = told["jobs"]["app-packages"]
    assert job["env"] == {"GRYPE_MATCH_STOCK_USING_CPES": "false"}, "a package is not matched by its name alone"
    fetched, tried, scanned = (step["run"] for step in job["steps"] if "run" in step)
    assert fetched == next(step["run"] for step in told["jobs"]["image"]["steps"] if "sha256sum" in step.get("run", ""))
    known = yaml.safe_load(re.search(r"<<'LOCK'\n(.*?)\nLOCK\n", tried, flags=re.S).group(1))
    assert known["packages"]["dio"]["version"] == "4.0.0" and known["packages"]["dio"]["source"] == "hosted"
    assert "--fail-on" not in tried and "jq -e " in tried and "exit 1" in tried, "red when nothing is found"
    lock = re.search(r"grype\" file:(\S+) ", scanned).group(1)
    assert lock == "apps/pos_app/pubspec.lock" and (REPO / lock).is_file()
    assert "--only-fixed" in scanned and "--fail-on high" in scanned
    passed_over = re.search(r"--config (\S+)", scanned).group(1)
    assert (REPO / passed_over).is_file()
    on = told[True]
    for event in ("push", "pull_request"):
        assert {lock, passed_over, ".github/workflows/audit.yml"} <= set(on[event]["paths"])
    elsewhere = yaml.safe_load((REPO / ".github" / "workflows" / "ci.yml").read_text())["jobs"]
    assert not set(told["jobs"]) & set(elsewhere), "two checks of one name on a pull request"


def test_the_scan_passes_over_nothing_without_a_reason():
    """.github/grype.yaml: each finding passed over names itself and says why, with the day it was written."""
    told = yaml.safe_load((REPO / ".github" / "grype.yaml").read_text())
    assert set(told) == {"ignore"}
    for rule in told["ignore"]:
        assert rule.get("vulnerability"), f"{rule} passes over more than one finding"
        assert re.match(r"20\d\d-\d\d-\d\d: \S", rule.get("reason", "")), f"{rule} does not say why, or when"
