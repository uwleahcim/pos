"""What docs/as-built.md says is design only is in no file that runs.

The architecture page describes what is planned beside what runs, in one voice, and it went on saying that
the backend used SQLAlchemy long after the stores were written without it (the audit of 2026-12-08). The
as-built page tells the two apart, and it would go the same way: the day somebody writes the first adapter
for a payment provider, a page that says "no payment provider is called anywhere" is wrong, and nothing
would say so.

Its last table is the part a test can hold. Each line names what the design describes and the words a file
would have to use to build it; this test looks for those words in the backend, the app and the files a hub
is installed from. A word that turns up fails it, and the fix is on the page: say what is built now, and take
the word off the line. A word in a comment counts too ("Stripe comes later" is news for that page as well).
"""

from __future__ import annotations

import re
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
PAGE = REPO / "docs" / "as-built.md"

LOOKED_IN = (
    ("backend/src/pos", "*.py"),
    ("apps/pos_app/lib", "*.dart"),
    ("backend", "pyproject.toml"),
    ("apps/pos_app", "pubspec.yaml"),
    ("infra/hub", "docker-compose.yml"),
    ("infra/hub", "hubctl"),
    ("infra/hub", "bootstrap.sh"),
)


def design_only() -> list[tuple[str, list[str]]]:
    """The lines of the page's last table: what the design describes, and the words no file names."""
    text = PAGE.read_text(encoding="utf-8")
    table = text[text.index("## Design only, by name") :]
    lines = []
    for row in re.findall(r"^\| (.+?) \| (.+?) \| (.+?) \|$", table, re.M)[2:]:  # past the head and its rule
        lines.append((row[0], re.findall(r"`([^`]+)`", row[2])))
    return lines


def files() -> list[Path]:
    found: list[Path] = []
    for folder, pattern in LOOKED_IN:
        found += sorted((REPO / folder).rglob(pattern)) if "*" in pattern else [REPO / folder / pattern]
    return found


def test_the_page_has_its_list():
    lines = design_only()
    assert len(lines) >= 15, "the table under 'Design only, by name' in docs/as-built.md was not read"
    assert all(words for _, words in lines), "a line of that table names no word to look for"


def test_what_the_page_calls_design_only_is_named_in_no_file_that_runs():
    lines = design_only()
    words = sorted({word for _, said in lines for word in said}, key=len, reverse=True)
    # a word, and not a piece of a longer one: `keg` is not in "kegerator", nor `adp` in "roadpath"
    looked_for = re.compile(r"(?<![a-z0-9])(" + "|".join(re.escape(word) for word in words) + r")(?![a-z0-9])", re.I)
    built: dict[str, list[str]] = {}
    for path in files():
        for match in looked_for.finditer(path.read_text(encoding="utf-8", errors="replace")):
            built.setdefault(match.group(1).lower(), []).append(str(path.relative_to(REPO)))
    said = {word: what for what, its_words in lines for word in its_words}
    assert not built, "docs/as-built.md calls these design only, and a file names them now: " + "; ".join(
        f"{said[word]} (`{word}` in {sorted(set(paths))[0]})" for word, paths in sorted(built.items())
    )


def test_the_hub_is_the_only_thing_the_repository_installs():
    """ "One home, not two": the page's first point. A folder beside `infra/hub` is a second home."""
    assert sorted(path.name for path in (REPO / "infra").iterdir() if path.is_dir()) == ["hub"]
