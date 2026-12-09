"""What the checks of a setting share.

A setting is checked where it is a setting of something: `clean_bag` beside the bag (`pos.orders.bag`),
`clean_printers` beside the printers (`pos.printing.printers`), and so on for each (`pos.settings` lists
them). Two small things more than one of them needs are here: a whole number within its bounds, and an id
made from a name.
"""

from __future__ import annotations

import itertools
import re
from typing import Any


def whole(value: Any, what: str, most: int) -> int:
    """`value` as a whole number from 0 to `most`. ValueError otherwise, naming it by `what`: a count that is
    true or false, has a fraction, or is out of its bounds is not taken."""
    if isinstance(value, bool) or not isinstance(value, int | float) or value != int(value):
        raise ValueError(f"{what} must be a whole number")
    if not 0 <= value <= most:
        raise ValueError(f"{what} is 0 (none) to {most}")
    return int(value)


def new_id(name: str, taken: set[str], kind: str) -> str:
    """An id from the name (`Soup & Salad` -> `soup-salad`), numbered when that one is taken; `kind` when
    the name has no letter or digit to make one from."""
    base = re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-")[:28] or kind
    if base not in taken:
        return base
    return next(f"{base}-{n}" for n in itertools.count(2) if f"{base}-{n}" not in taken)
