"""Words on one line, done one way (`pos.words`; the audit of 2026-12-08, "Small readers copied"), and
text as the hub can keep it (the audit of 2026-12-09, "A note cut through an emoji")."""

from __future__ import annotations

import re
from pathlib import Path

import pytest

from pos.words import keepable, kept, one_line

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


@pytest.mark.parametrize(
    ("sent", "held"),
    [
        ("no oyster sauce", "no oyster sauce"),
        ("", ""),
        ("two\nlines\tand a tab", "two\nlines\tand a tab"),  # kept as it came: this is no tidying
        ("severe 🥜", "severe 🥜"),  # a whole emoji is text like any other
        ("陈 琳达", "陈 琳达"),
        ("severe \ud83e", "severe "),  # the first half of that emoji, as a cut through it leaves it
        ("\udd5c severe", " severe"),  # and the second half
        ("a\ud83d\ud83db", "ab"),  # two first halves are no pair
        ("Lin\x00da", "Linda"),  # a NUL is taken out, with nothing in its place
        ("\x00", ""),
        ("é\x00\ud800", "é"),
    ],
)
def test_text_is_kept_without_a_nul_and_without_half_a_pair(sent, held):
    assert keepable(sent) == held
    held.encode("utf-8")  # what PostgreSQL and an answer both need
    assert keepable(held) is held  # and what needs nothing is the same text, not a copy


def test_every_text_of_what_json_held_is_cleaned_wherever_it_is():
    half, nul = "\ud83d", "\x00"
    parsed = {
        "note": "cold" + half,
        "key" + nul: 1,
        "list": ["a" + nul, 7, 2.5, None, True, ["deep" + half, {"deeper" + half: "x" + nul}]],
        "same": {"plain": "as it came", "汉": "字"},
    }
    same = parsed["same"]
    assert kept(parsed) is parsed  # changed in place: nobody else holds what a parser just made
    assert parsed == {
        "note": "cold",
        "key": 1,
        "list": ["a", 7, 2.5, None, True, ["deep", {"deeper": "x"}]],
        "same": {"plain": "as it came", "汉": "字"},
    }
    assert parsed["same"] is same
    assert kept("x" + nul) == "x" and kept(7) == 7 and kept(None) is None and kept([]) == []


def test_two_keys_that_come_to_the_same_are_one_key():
    """`{"a": 1, "a\\u0000": 2}`: the cleaned key takes the place of the other, and nothing is raised."""
    assert kept({"a": 1, "a\x00": 2}) == {"a": 2}


def test_what_is_nested_very_deep_is_walked_without_falling_over():
    deep: list = []
    inner = deep
    for _ in range(100_000):
        inner.append([])
        inner = inner[0]
    inner.append("x\x00")
    kept(deep)
    assert inner == ["x"]
