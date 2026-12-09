"""Words on one line, done one way (`pos.words`; the audit of 2026-12-08, "Small readers copied")."""

from __future__ import annotations

import re
from pathlib import Path

import pytest

from pos.words import one_line

SOURCE = Path(__file__).resolve().parents[1] / "src" / "pos"


@pytest.mark.parametrize(
    ("typed", "kept"),
    [
        ("Linda Chen", "Linda Chen"),
        ("  Linda   Chen  ", "Linda Chen"),
        ("Linda\tChen\r\nparty of six", "Linda Chen party of six"),
        ("Lin\x00da\x07 Chen\x1b[31m", "Lin da Chen [31m"),  # what cannot be printed is a blank, not gone
        ("no​break", "no break"),  # a zero-width space pasted in with the rest
        ("陈 琳达　来了", "陈 琳达 来了"),  # the wide blank Chinese is typed with is a blank
        ("", ""),
        (" \n\t ", ""),
    ],
)
def test_words_come_out_on_one_line_with_nothing_that_cannot_be_printed(typed, kept):
    assert one_line(typed) == kept
    assert one_line(kept) == kept  # and tidying what is tidy changes nothing


def test_the_tidying_is_written_out_in_one_place():
    """Seven modules had this line each, and the next one imports it."""
    tidying = re.compile(r'" "\.join\(\s*""\.join\(\s*ch if ch\.isprintable\(\) else " " for ch in')
    written_out = sorted(
        str(path.relative_to(SOURCE))
        for path in SOURCE.rglob("*.py")
        if tidying.search(path.read_text(encoding="utf-8"))
    )
    assert written_out == ["words.py"]
