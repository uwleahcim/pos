"""The README is an index, and it stays one (review of 2026-12-06: "the README has become a long feature
catalogue; move that catalogue under docs/ and keep the README as a short index").

It names every document of `docs/` once, by area, as a link. The paragraph on each feature is in
`docs/features.md`. Three things would undo that quietly, so each is held here:

- a document written and never listed, which nobody then finds;
- a link, in the README or in the catalogue, to a document that was renamed or removed;
- the README growing a paragraph per feature again.
"""

from __future__ import annotations

import re

from .hub.rig import REPO

README = REPO / "README.md"
FEATURES = REPO / "docs" / "features.md"

MOST = 150
"""Lines the README may have. It had 347 as a catalogue and 99 on the day it became an index."""

LINK = re.compile(r"\[[^\]]+\]\(([^)\s]+)\)")
NAMED = re.compile(r"`((?:docs|infra|spikes|backend|apps)/[^`\s]*)`")


def linked() -> list[str]:
    """Every place in the repository the README links to, as written."""
    return [target for target in LINK.findall(README.read_text()) if "://" not in target]


def test_the_readme_links_every_document_of_docs():
    written = {f"docs/{path.name}" for path in (REPO / "docs").glob("*.md")}
    unlisted = sorted(written - set(linked()))
    assert not unlisted, f"give each of these a link in README.md, under its area: {unlisted}"


def test_the_readme_links_a_document_once():
    seen = linked()
    twice = sorted({target for target in seen if seen.count(target) > 1} - {"docs/hub-operations.md"})
    assert not twice, f"linked more than once in README.md: {twice}"  # hub-operations: Start here, and its area


def test_every_link_of_the_readme_leads_somewhere():
    gone = sorted(target for target in linked() if not (REPO / target.split("#")[0]).exists())
    assert not gone, f"README.md links to what is not there: {gone}"


def test_every_path_the_readme_and_the_catalogue_name_is_there():
    for page in (README, FEATURES):
        gone = sorted({path for path in NAMED.findall(page.read_text()) if not (REPO / path.rstrip("/")).exists()})
        assert not gone, f"{page.relative_to(REPO)} names what is not there: {gone}"


def test_the_readme_stays_an_index():
    lines = len(README.read_text().splitlines())
    assert lines <= MOST, f"README.md has {lines} lines, over {MOST}: a paragraph on a feature goes in docs/features.md"
