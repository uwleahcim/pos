"""Words somebody typed or a service sent, put on one line: the one way it is done.

A name, a note, a reason: whatever of it cannot be printed (a tab, a line break, a control character pasted
in with the rest) becomes a blank, and a run of blanks becomes one. Seven modules each wrote this out for
themselves (the audit of 2026-12-08, "Small readers copied"). What differs between them stays with each: what
it takes for words at all, how long they may be, and what it says when they will not do.
"""

from __future__ import annotations


def one_line(text: str) -> str:
    """`text` on one line: nothing that cannot be printed, no run of blanks, none at either end."""
    return " ".join("".join(ch if ch.isprintable() else " " for ch in text).split())
