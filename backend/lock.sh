#!/usr/bin/env bash
# Writes the two lock files beside this script again, from pyproject.toml and what PyPI has today:
#
#   requirements.lock      what the backend image installs (backend/Dockerfile): every package the backend
#                          runs on, at one version, with the checksums of its files. pip refuses a file that
#                          does not match (--require-hashes).
#   requirements-dev.lock  the same and, held to the same versions, what the tests and the checks run with
#                          (pytest, pytest-xdist, hypothesis, ruff, import-linter) and what installs the backend
#                          for them (hatchling).
#
#   backend/lock.sh            keeps every version that still fits pyproject.toml (after a change to it)
#   backend/lock.sh --upgrade  moves every package to its newest version
#
# Needs uv (https://docs.astral.sh/uv/). Run the tests after it, and commit both files together.
set -euo pipefail
cd "$(dirname "$0")"
compile() {
  uv pip compile --quiet --universal --python-version 3.12 --generate-hashes --no-annotate \
    --custom-compile-command "backend/lock.sh" "$@"
}
compile pyproject.toml -o requirements.lock "$@"
printf 'hatchling\neditables\n' | compile pyproject.toml - --extra dev -c requirements.lock -o requirements-dev.lock "$@"
