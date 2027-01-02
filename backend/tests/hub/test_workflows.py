"""The workflows GitHub runs for this repository (.github/workflows): the token they are handed, and the
actions they run, which are other people's code with that token in hand."""

from __future__ import annotations

import importlib.util
import json
import os
import re
import runpy
import subprocess
import sys
import tomllib
from pathlib import Path
from typing import Any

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
    everything. One job reads one thing more: what an earlier run of the tests came to (.github/tested.py)."""
    told = yaml.safe_load(path.read_text())
    assert told["permissions"] == {"contents": "read"}
    for name, job in told["jobs"].items():
        if (path.name, name) == ("ci.yml", "changes"):
            assert job["permissions"] == {"contents": "read", "actions": "read"}
            continue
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


def a_shell_s(path: Path) -> bool:
    first = path.read_bytes()[:200].split(b"\n")[0]
    return re.match(rb"#!.*\b(ba|da)?sh\b|# shellcheck shell=", first) is not None


def test_every_script_of_the_hub_is_linted():
    """`infra/hub/copies` came with two, and the step names its files one by one."""
    told = yaml.safe_load((REPO / ".github" / "workflows" / "ci.yml").read_text())
    lint = next(step["run"] for step in told["jobs"]["hub"]["steps"] if "shellcheck" in step.get("run", ""))
    there = [path for path in (REPO / "infra" / "hub").rglob("*") if path.is_file() and a_shell_s(path)]
    assert len(there) >= 8 and {str(path.relative_to(REPO)) for path in there} <= set(lint.split())


def test_what_runs_on_a_mac_is_tried_on_a_mac():
    """`pos-copies` runs in the `sh` of a Mac, with a Mac's own `sed`, `find` and `df`: no Linux machine says that
    it works there."""
    told = yaml.safe_load((REPO / ".github" / "workflows" / "apple-build.yml").read_text())
    job = told["jobs"]["apple"]
    assert job["runs-on"].startswith("macos-") and told[True]["schedule"]
    step = next(step for step in job["steps"] if "tests/hub/test_copies_there.py" in step.get("run", ""))
    assert "--require-hashes" in step["run"]
    # (with the app's build broken, too)
    assert step["if"] == "${{ !cancelled() }}"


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
    """.github/grype.yaml and .github/pip-audit.toml: each finding passed over names itself and says why, with
    the day it was written. One of a Python package names the package too: a flaw is passed over for what
    this hub does with that package, and for no other."""
    told = yaml.safe_load((REPO / ".github" / "grype.yaml").read_text())
    assert set(told) == {"ignore"}
    for rule in told["ignore"]:
        assert rule.get("vulnerability"), f"{rule} passes over more than one finding"
        assert re.match(r"20\d\d-\d\d-\d\d: \S", rule.get("reason", "")), f"{rule} does not say why, or when"
    told = tomllib.loads((REPO / ".github" / "pip-audit.toml").read_text())
    assert set(told) <= {"ignore"}
    for rule in told.get("ignore", []):
        assert set(rule) == {"vulnerability", "package", "reason"}, rule
        assert re.fullmatch(r"(CVE|GHSA|PYSEC)-[\w-]+", rule["vulnerability"]) and rule["package"], rule
        assert re.match(r"20\d\d-\d\d-\d\d: \S", rule["reason"]), f"{rule} does not say why, or when"


def shard(*asked: str | int, cwd: Path) -> subprocess.CompletedProcess[str]:
    """.github/shard.py, as a job runs it."""
    command = [sys.executable, str(REPO / ".github" / "shard.py"), *map(str, asked)]
    return subprocess.run(command, cwd=cwd, capture_output=True, text=True)


@pytest.mark.parametrize(
    ("part", "folder", "tests"), [("backend", "backend", "test_*.py"), ("app", "apps/pos_app", "*_test.dart")]
)
def test_every_file_of_tests_runs_on_one_of_the_machines_and_on_no_other(part, folder, tests):
    """The tests of the hub and those of the app are each dealt out over a few machines, by file. A file nobody
    runs would be found out by nobody."""
    job = yaml.safe_load((REPO / ".github" / "workflows" / "ci.yml").read_text())["jobs"][part]
    machines = job["strategy"]["matrix"]["shard"]
    assert machines == list(range(1, len(machines) + 1))
    [step] = [step for step in job["steps"] if "shard.py" in step.get("run", "")]
    asked = re.search(r"python3 (?:\.\./)+\.github/shard\.py (.*)\)\"", step["run"])
    assert asked and step["env"] == {"SHARD": "${{ matrix.shard }}"}
    where, pattern = asked[1].replace(f'"$SHARD" {len(machines)} ', "").replace("'", "").split()
    assert pattern == tests
    dealt = [shard(n, len(machines), where, pattern, cwd=REPO / folder).stdout.split() for n in machines]
    every = [str(path.relative_to(REPO / folder)) for path in (REPO / folder / where).rglob(tests)]
    assert sorted(file for files in dealt for file in files) == sorted(every)
    assert all(dealt), "a machine with nothing to do"


def test_a_file_written_down_as_slow_is_a_file_of_tests():
    """One that was renamed would be dealt by its size again, and nobody would be told."""
    slow = runpy.run_path(str(REPO / ".github" / "shard.py"))["SLOWER"]
    folders = {"tests": REPO / "backend", "test": REPO / "apps" / "pos_app"}
    assert [file for file in slow if not (folders[file.split("/")[0]] / file).is_file()] == []


def test_a_machine_with_nothing_to_run_is_red_and_does_not_run_everything(tmp_path):
    """`pytest` with no file named runs them all, and a job that was dealt nothing would look green."""
    nothing = shard(1, 2, "tests", "test_*.py", cwd=tmp_path)
    assert nothing.returncode != 0 and nothing.stdout == ""
    (tmp_path / "test_one.py").write_text("")
    assert shard(2, 2, ".", "test_*.py", cwd=tmp_path).returncode != 0
    assert shard(3, 2, ".", "test_*.py", cwd=tmp_path).returncode != 0
    assert shard(1, 2, ".", "test_*.py", cwd=tmp_path).stdout == "test_one.py\n"


@pytest.fixture
def pushed(tmp_path: Path) -> Path:
    """A clone as a job has it, one commit after the one that is on `origin`."""
    git = ["git", "-c", "user.name=x", "-c", "user.email=x@example.com", "-c", "init.defaultBranch=main"]
    subprocess.run([*git, "init", "-q", "--bare", str(tmp_path / "origin")], check=True)
    subprocess.run([*git, "clone", "-q", str(tmp_path / "origin"), str(tmp_path / "here")], check=True)
    here = tmp_path / "here"
    subprocess.run([*git, "commit", "-q", "--allow-empty", "-m", "before"], cwd=here, check=True)
    subprocess.run([*git, "push", "-q", "origin", "HEAD:main"], cwd=here, check=True)
    return here


@pytest.mark.parametrize(
    ("touched", "kinds"),
    [
        ("backend/src/pos/api/machine.py", ["arm64"]),
        ("apps/pos_app/pubspec.lock", ["arm64"]),
        ("docs/requirements.lock", ["arm64"]),
        ("backend/Dockerfile", ["arm64", "x86-64"]),
        ("backend/requirements.lock", ["arm64", "x86-64"]),
        ("backend/requirements-dev.lock", ["arm64", "x86-64"]),
        ("infra/hub/docker-compose.yml", ["arm64", "x86-64"]),
        ("infra/hub/ci/hub-check.sh", ["arm64", "x86-64"]),
        (".github/workflows/ci.yml", ["arm64", "x86-64"]),
        (None, ["arm64", "x86-64"]),  # what it is compared with is not there: a branch pushed anew
    ],
)
def test_the_hub_is_tried_on_the_kinds_of_processor_a_change_may_matter_to(pushed, tmp_path, touched, kinds):
    """The restaurant's hub is a virtual machine on a Mac (arm64), a mini PC is x86-64, and a part of the image
    that is not made for one of them is a hub that cannot build its update. The code is the same on both."""
    jobs = yaml.safe_load((REPO / ".github" / "workflows" / "ci.yml").read_text())["jobs"]
    [step] = [step for step in jobs["changes"]["steps"] if step.get("id") == "processors"]
    if touched:
        (pushed / touched).parent.mkdir(parents=True, exist_ok=True)
        (pushed / touched).write_text("x")
        subprocess.run(["git", "add", "."], cwd=pushed, check=True)
        who = ["-c", "user.name=x", "-c", "user.email=x@example.com"]
        subprocess.run(["git", *who, "commit", "-q", "-m", "after"], cwd=pushed, check=True)
    said = tmp_path / "said"
    env = {**os.environ, "BASE": "main" if touched else "0" * 40, "GITHUB_OUTPUT": str(said)}
    subprocess.run(["bash", "-e", "-c", step["run"]], cwd=pushed, env=env, check=True, capture_output=True)
    name, _, value = said.read_text().strip().partition("=")
    assert (name, json.loads(value)) == ("processors", kinds)


def test_the_hub_is_tried_on_both_kinds_of_processor_when_nobody_says():
    """A run started by hand asks nothing beforehand."""
    hub = yaml.safe_load((REPO / ".github" / "workflows" / "ci.yml").read_text())["jobs"]["hub"]
    otherwise = re.fullmatch(
        r"\$\{\{ fromJSON\(needs\.changes\.outputs\.processors \|\| '(.*)'\) \}\}",
        hub["strategy"]["matrix"]["processor"],
    )
    assert otherwise and json.loads(otherwise[1]) == ["arm64", "x86-64"]
    assert hub["runs-on"] == "${{ matrix.processor == 'arm64' && 'ubuntu-24.04-arm' || 'ubuntu-latest' }}"


READER = REPO / ".github" / "pip_audit.py"
"""What reads pip-audit's answer about one lock, and says what turns the `packages` job red."""


def reader() -> Any:
    spec = importlib.util.spec_from_file_location("pip_audit_reader", READER)
    assert spec and spec.loader
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


LOCK = "pillow==13.0.0 \\\n    --hash=sha256:ab\nPyYAML==6.0.3 \\\n    --hash=sha256:cd\n"
"""A lock of two packages, written as `backend/lock.sh` writes one."""
PASSED = {"vulnerability": "CVE-2026-0001", "package": "Pillow", "reason": "2026-12-25: the hub never calls it."}


def answer(*flaws: dict[str, Any], of: str = "pillow") -> dict[str, Any]:
    """pip-audit's answer (`-f json`) about LOCK, with these flaws of one of its packages."""
    packages = [
        {"name": "pillow", "version": "13.0.0", "vulns": []},
        {"name": "pyyaml", "version": "6.0.3", "vulns": []},
    ]
    next(package for package in packages if package["name"] == of)["vulns"] = list(flaws)
    return {"dependencies": packages, "fixes": []}


def flaw(named: str = "CVE-2026-0001", *, mended_in: tuple[str, ...] = (), also: tuple[str, ...] = ()) -> Any:
    return {"id": named, "fix_versions": list(mended_in), "aliases": list(also), "description": "..."}


def test_the_python_packages_are_asked_about_and_the_answer_is_read():
    """The `packages` job of the audit: both locks are asked of the Python advisory database as they are
    written (every line with its checksums, nothing resolved again), by pip-audit at one version. Its own
    ending is not gone by, since it ends the same way for a flaw found and for an answer it could not get:
    the answer is written down and read by .github/pip_audit.py, in the same step. A change to a lock, to
    what is passed over or to the reader asks again."""
    told = yaml.safe_load((REPO / ".github" / "workflows" / "audit.yml").read_text())
    job = told["jobs"]["packages"]
    assert job["defaults"] == {"run": {"working-directory": "backend"}}
    asked = [step["run"] for step in job["steps"] if "run" in step]
    locks = []
    for script in asked:
        audit, read = script.strip().splitlines()
        found = re.fullmatch(
            r"uvx pip-audit@\d+\.\d+\.\d+ --require-hashes --disable-pip -r (\S+) -f json -o (\S+) \|\| true", audit
        )
        assert found, audit
        lock, written = found.groups()
        assert read == f"python3 ../.github/pip_audit.py {lock} {written}", "the answer is read, and by the reader"
        assert (REPO / "backend" / lock).is_file()
        locks.append(lock)
    assert locks == ["requirements.lock", "requirements-dev.lock"]
    assert job["steps"][-1]["if"] == "${{ !cancelled() }}", "the second lock is asked about whatever the first said"
    assert READER.is_file()
    on = told[True]
    for event in ("push", "pull_request"):
        assert {
            *(f"backend/{lock}" for lock in locks),
            ".github/pip-audit.toml",
            ".github/pip_audit.py",
            ".github/workflows/audit.yml",
        } <= set(on[event]["paths"])


def test_a_flaw_of_a_python_package_is_red_until_somebody_has_read_it():
    """With a mending version or without: nothing is passed over because nobody has mended it. An unmended
    flaw of a package the hub runs on is read by somebody, who writes down why the hub can run with it."""
    judged = reader().judged
    assert judged(LOCK, answer(), []) == ([], [])
    red, said = judged(LOCK, answer(flaw(mended_in=("13.0.1", "14.0.0"))), [])
    assert len(red) == 1 and not said
    assert "pillow 13.0.0: CVE-2026-0001" in red[0] and "13.0.1" in red[0] and "lock.sh --upgrade" in red[0]
    red, said = judged(LOCK, answer(flaw()), [])
    assert len(red) == 1 and not said
    assert "pillow 13.0.0" in red[0] and "CVE-2026-0001" in red[0] and ".github/pip-audit.toml" in red[0]
    # one passed over for another package, or another flaw of the same package, is not passed over here
    assert judged(LOCK, answer(flaw()), [{**PASSED, "package": "pyyaml"}])[0]
    assert judged(LOCK, answer(flaw("CVE-2026-0002")), [PASSED])[0]
    assert len(judged(LOCK, answer(flaw(), flaw("CVE-2026-0002")), [PASSED])[0]) == 1


def test_a_flaw_no_version_mends_yet_is_passed_over_once_it_is_written_down_why():
    """And said in the log each time, with the reason, so that it is not forgotten. The flaw is known by any
    of its names: the advisory databases give one flaw several (CVE-, GHSA-, PYSEC-)."""
    judged = reader().judged
    red, said = judged(LOCK, answer(flaw()), [PASSED])
    assert not red and len(said) == 1
    assert "pillow 13.0.0" in said[0] and "CVE-2026-0001" in said[0] and "the hub never calls it" in said[0]
    red, said = judged(LOCK, answer(flaw("PYSEC-2026-9", also=("GHSA-aaaa-bbbb-cccc", "CVE-2026-0001"))), [PASSED])
    assert not red and len(said) == 1


def test_a_flaw_passed_over_is_red_again_the_day_a_version_mends_it():
    """Nothing else would say that the pin can move now: what is passed over is not looked at by hand every
    week. The line says what to do: the lock, and the finding out of the list."""
    red, said = reader().judged(LOCK, answer(flaw(mended_in=("13.0.1",))), [PASSED])
    assert len(red) == 1 and not said
    assert "13.0.1" in red[0] and "lock.sh --upgrade" in red[0] and ".github/pip-audit.toml" in red[0]


def test_an_answer_that_is_not_about_every_package_of_the_lock_is_red():
    """pip-audit ends the same way when it could not reach the advisory database, so the reader goes by what
    was answered: every package of the lock, at the version locked (a name is one name however it is
    written), or the job is red.

    A package the lock holds for some machines only (`; sys_platform == 'win32'`) is left out of the answer
    where it does not apply, and that is no gap. One pip-audit says it could not ask about is, whichever."""
    judged = reader().judged
    whole = answer()
    assert judged(LOCK, whole, []) == ([], [])
    for part in (
        {"dependencies": whole["dependencies"][:1], "fixes": []},
        {"dependencies": [], "fixes": []},
        {"dependencies": [whole["dependencies"][0], {"name": "pyyaml", "skip_reason": "could not be read"}]},
        {"dependencies": [whole["dependencies"][0], {"name": "pyyaml", "version": "6.0.2", "vulns": []}]},
    ):
        red, _ = judged(LOCK, part, [])
        assert red and all("no answer" in line for line in red) and "pyyaml 6.0.3" in red[-1], part
    elsewhere = LOCK + "colorama==0.4.6 ; sys_platform == 'win32' \\\n    --hash=sha256:ef\n"
    assert judged(elsewhere, whole, []) == ([], []), "not asked about here, and not missed"
    here = {"dependencies": [*whole["dependencies"], {"name": "colorama", "version": "0.4.6", "vulns": [flaw()]}]}
    assert len(judged(elsewhere, here, [])[0]) == 1, "asked about where it applies, and its flaw is red"
    for part in (
        {"dependencies": [*whole["dependencies"], {"name": "colorama", "skip_reason": "could not be read"}]},
        {"dependencies": [*whole["dependencies"], {"name": "colorama", "version": "0.4.5", "vulns": []}]},
    ):
        red, _ = judged(elsewhere, part, [])
        assert len(red) == 1 and "colorama" in red[0] and "no answer" in red[0], part


def test_the_reader_is_red_when_it_is_run_and_says_what_it_found(tmp_path):
    """As the job runs it: the lock, the answer written down, the list beside the reader. Red is an ending
    other than 0; no answer at all (pip-audit never wrote one) is red too."""
    import json

    (tmp_path / "requirements.lock").write_text(LOCK)

    def run(found: dict[str, Any] | None, passed_over: str = "") -> subprocess.CompletedProcess[str]:
        folder = tmp_path / "github"
        folder.mkdir(exist_ok=True)
        (folder / "pip_audit.py").write_text(READER.read_text())
        (folder / "pip-audit.toml").write_text(passed_over)
        written = tmp_path / "answer.json"
        written.unlink(missing_ok=True)
        if found is not None:
            written.write_text(json.dumps(found))
        asked = [sys.executable, str(folder / "pip_audit.py"), str(tmp_path / "requirements.lock"), str(written)]
        return subprocess.run(asked, capture_output=True, text=True)

    assert run(answer()).returncode == 0
    red = run(answer(flaw()))
    assert red.returncode == 1 and "CVE-2026-0001" in red.stdout
    rule = '[[ignore]]\nvulnerability = "CVE-2026-0001"\npackage = "pillow"\nreason = "2026-12-25: never called."\n'
    passed = run(answer(flaw()), rule)
    assert passed.returncode == 0 and "never called" in passed.stdout
    assert run(answer(flaw(mended_in=("13.0.1",))), rule).returncode == 1
    assert run(None).returncode != 0


def test_what_a_flaw_is_passed_over_for_is_still_so():
    """Each reason in .github/pip-audit.toml leans on what the hub does not do. CVE-2026-137940 (Pillow, no
    version mends it): a crash in `ImageMath`'s divide and modulo, which the hub never calls. The day a
    module of the hub does, this fails and the finding is read again."""
    told = tomllib.loads((REPO / ".github" / "pip-audit.toml").read_text())
    if any(rule["vulnerability"] == "CVE-2026-137940" for rule in told.get("ignore", [])):
        calls = [path.name for path in (REPO / "backend" / "src").rglob("*.py") if "ImageMath" in path.read_text()]
        assert not calls, f"{calls} use ImageMath: read .github/pip-audit.toml again"
