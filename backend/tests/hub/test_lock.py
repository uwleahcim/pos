"""The backend image is built from one version of every package it runs on, each checked against its
checksum (backend/requirements.lock, written by backend/lock.sh). Before, `pip install .` took whatever
PyPI had on the day a hub was updated: two hubs built a week apart ran different code, and nobody had
tested either."""

from __future__ import annotations

import re
import tomllib

from packaging.requirements import Requirement
from packaging.utils import canonicalize_name
from packaging.version import Version

from .rig import REPO

BACKEND = REPO / "backend"


def pins(name: str) -> dict[str, tuple[str, int]]:
    """A lock file's packages: name -> (version, how many checksums)."""
    found: dict[str, tuple[str, int]] = {}
    text = (BACKEND / name).read_text().replace("\\\n", " ")
    for line in text.splitlines():
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        entry = re.match(r"([A-Za-z0-9._-]+)==([^\s;]+)", line)
        assert entry, f"{name}: a line that pins nothing: {line[:80]}"
        found[canonicalize_name(entry[1])] = (entry[2], len(re.findall(r"--hash=sha256:[0-9a-f]{64}", line)))
    return found


def wanted() -> tuple[list[Requirement], list[Requirement]]:
    project = tomllib.loads((BACKEND / "pyproject.toml").read_text())["project"]
    runs = [Requirement(line) for line in project["dependencies"]]
    return runs, [Requirement(line) for line in project["optional-dependencies"]["dev"]]


def test_every_package_the_backend_runs_on_is_one_version_with_its_checksums():
    lock = pins("requirements.lock")
    assert len(lock) >= 30
    assert all(count >= 1 for _, count in lock.values())
    runs, _ = wanted()
    for need in runs:
        version, _ = lock[canonicalize_name(need.name)]
        assert need.specifier.contains(Version(version)), f"{need}: the lock has {version} (backend/lock.sh)"


def test_what_the_tests_run_on_is_what_the_image_runs_on():
    lock, dev = pins("requirements.lock"), pins("requirements-dev.lock")
    assert {name: dev.get(name) for name in lock} == lock
    _, tools = wanted()
    for need in tools:
        assert need.specifier.contains(Version(dev[canonicalize_name(need.name)][0])), need
    assert "hatchling" in dev and "pytest" in dev and "pytest-xdist" in dev and "ruff" in dev
    assert "pytest" not in lock and "ruff" not in lock  # the image carries no test tools


def test_the_image_installs_the_lock_and_nothing_pip_would_choose_itself():
    dockerfile = (BACKEND / "Dockerfile").read_text().replace("\\\n", " ")
    installs = [
        line for line in dockerfile.splitlines() if re.search(r"\bpip3? install\b", line) and "#" not in line[:1]
    ]
    assert installs, "the image installs nothing?"
    for line in installs:
        assert "--require-hashes" in line and "-r requirements.lock" in line, line
        # pip then also refuses to go on when a package needs one that the lock does not name
        assert "--no-deps" not in line, line
    # the backend's own code is copied in as it is: no build of it, so no build tool fetched unpinned
    assert re.search(r"^COPY src/pos \S*site-packages/pos$", dockerfile, re.M)


def test_the_models_are_still_checked_against_their_checksums():
    dockerfile = (BACKEND / "Dockerfile").read_text()
    assert dockerfile.count("sha256sum -c -") == 2
