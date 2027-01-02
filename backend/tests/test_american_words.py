"""What the hub says to the people at the restaurant, on a screen, on paper and in a text, is spelled as in the United
States. (The guides, the names in the code and what the code says to its reader keep the spelling they have.)"""

from __future__ import annotations

import ast
import re
from pathlib import Path

SOURCE = Path(__file__).resolve().parents[1] / "src"

BRITISH = re.compile(
    r"\b\w*(?:colour|favour|flavour|honour|labour|neighbour|behaviour|organis|recognis|realis|apologis|customis|"
    r"summaris|synchronis|authoris|catalogue|programme|cheque|grey|licence|travell|labell|enrolment|takeaway|"
    r"postcode)\w*",
    re.IGNORECASE,
)
"""British spellings of words a restaurant uses. "Cancelled" is written with one l and with two there, and stays."""


def said(code: str) -> list[str]:
    """The sentences in `code`: strings with a space in them that no function, class or name is described by."""
    tree = ast.parse(code)
    described = {
        id(line.value)
        for part in ast.walk(tree)
        if isinstance(body := getattr(part, "body", None), list)
        for line in body
        if isinstance(line, ast.Expr)
    }
    return [
        part.value
        for part in ast.walk(tree)
        if isinstance(part, ast.Constant)
        and isinstance(part.value, str)
        and " " in part.value
        and id(part) not in described
    ]


def test_what_the_hub_says_is_spelled_as_in_the_united_states() -> None:
    found = [
        f"{file.relative_to(SOURCE)}: {words}"
        for file in sorted(SOURCE.rglob("*.py"))
        for words in said(file.read_text())
        if BRITISH.search(words)
    ]
    assert found == []


def test_the_scan_reads_what_is_said_and_not_what_something_is_called() -> None:
    code = '''
"""A colour of its own."""
row["organisation"] = f"for the {colour} organisation"
NAME = 24
"""How long an organisation's name is."""
'''
    assert [words for words in said(code) if BRITISH.search(words)] == [" organisation"]
