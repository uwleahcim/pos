"""What the restaurant says of itself: its name, where it is, how to reach it and when it is open.

A manager types these once (Location settings, "Restaurant details"; the location's `restaurant` setting,
checked by `clean_restaurant` here) and the papers print them: each is a piece of a bill's layout that
can be turned on, moved and sized by itself (`pos.printing.layouts`), and a word a custom text or a 2D
barcode on any paper can ask for (`{restaurant_phone}`).

Before the restaurant had a page of its own, the top of the bill was a few lines typed under "The bill"
(the `bill` setting's `header`: the first line printed big, the rest under it). Until the details are saved
once, those lines stand in (`carried_over`): the first as the name and the rest as the address, so a bill
prints as it did the day before.
"""

from __future__ import annotations

from collections.abc import Mapping, Sequence
from dataclasses import dataclass
from typing import Any

PARTS = ("name", "address", "phone", "fax", "email", "website", "hours")
"""Every detail by its name in the setting, in the order a page asks for them and a bill prints them."""
LINES = ("address", "hours")
"""The details that take several lines; each of the others is one line."""


@dataclass(frozen=True)
class Restaurant:
    name: str = ""
    address: tuple[str, ...] = ()  # as it stands on an envelope: the street, then the town
    phone: str = ""
    fax: str = ""
    email: str = ""
    website: str = ""
    hours: tuple[str, ...] = ()  # a line for each stretch of the week: "Mon-Thu 11:30 AM - 9:30 PM"

    def __bool__(self) -> bool:
        return any(getattr(self, part) for part in PARTS)

    def head(self) -> tuple[str, ...]:
        """The top of a bill nobody laid out by hand: the name, the address and the phone number, a line
        each (an empty line of the address is a gap on the paper). The name prints big."""
        return (*((self.name,) if self.name else ()), *self.address, *((self.phone,) if self.phone else ()))

    def words(self) -> dict[str, str]:
        """Each detail as the words a custom text or a 2D barcode puts in for `{restaurant_...}`: an
        address on one line, as it is written in a sentence, and the hours a line each."""
        return {
            "restaurant_address": ", ".join(line for line in self.address if line),
            "restaurant_phone": self.phone,
            "restaurant_fax": self.fax,
            "restaurant_email": self.email,
            "restaurant_website": self.website,
            "restaurant_hours": "\n".join(self.hours),
        }

    def as_setting(self) -> dict[str, Any]:
        """The details as the `restaurant` setting holds them (`restaurant_from` reads them back)."""
        return {part: list(getattr(self, part)) if part in LINES else getattr(self, part) for part in PARTS}


MADE_UP = Restaurant(
    name="Golden Dragon Kitchen",
    address=("142 Harbor Ave", "Winchester, MA 01890"),
    phone="(781) 555-0199",
    fax="(781) 555-0198",
    email="hello@goldendragon.example",
    website="goldendragon.example",
    hours=("Mon-Thu 11:30 AM - 9:30 PM", "Fri-Sat 11:30 AM - 10:30 PM", "Sun 12:00 PM - 9:30 PM"),
)
"""The restaurant on a sample paper while the location has said nothing of itself: a name, an address and
the rest, so a manager laying out a bill sees where each would stand."""


def restaurant_from(setting: Mapping[str, Any]) -> Restaurant:
    """The details as the `restaurant` setting holds them."""

    def said(part: str) -> Any:
        value = setting.get(part)
        return tuple(str(text) for text in value or ()) if part in LINES else str(value or "")

    return Restaurant(**{part: said(part) for part in PARTS})


def carried_over(header: Sequence[str], named: str = "") -> Restaurant:
    """What stands in until the details are saved once: the lines typed at the top of the bill (`header`),
    the first as the name and the rest as the address, so the bill prints them as it always has; with no
    such lines, the hub's own name for the restaurant (`named`), as the bill was headed then."""
    lines = tuple(header) or ((named,) if named else ())
    return Restaurant(name=lines[0] if lines else "", address=tuple(lines[1:]))


# --- its setting, as a manager may set it -------------------------------------------------------------------------

RESTAURANT_LINES_MAX = 8
"""The most lines the restaurant's address or its hours take: as many as the top of the bill held before
they had boxes of their own, so what was typed there can be kept as it is."""
RESTAURANT_LINE_MAX = 64
"""The longest line of any of the restaurant's details, as a line at the top of the bill was."""
RESTAURANT_WORDS = {
    "name": "name",
    "address": "address",
    "phone": "phone number",
    "fax": "fax number",
    "email": "email address",
    "website": "website",
    "hours": "hours",
}
"""Each of the restaurant's details as a refusal names it."""
DEFAULT_RESTAURANT: dict[str, Any] = {
    "name": "",
    "address": [],
    "phone": "",
    "fax": "",
    "email": "",
    "website": "",
    "hours": [],
    "saved": False,
}
"""The `restaurant` setting to start with. Nothing until a manager types it: what the restaurant is called and where
it is are the owner's to say. Not saved yet: the lines typed at the top of the bill stand in
(`pos.restaurant.carried_over`)."""


def clean_restaurant(data: Mapping[str, Any]) -> dict[str, Any]:
    """The restaurant's details as the app may set them, checked: `name`, `phone`, `fax`, `email` and
    `website`, a line each, and `address` and `hours`, each a list of lines (an empty line between two others
    is a gap on the paper; the ones at either end are dropped). Each is printed as it is typed: a phone
    number is not reshaped, and an address that is not an email address is not refused. What comes out is
    marked `saved`: from here on the papers print these and not the lines once typed at the top of the bill.
    Raises ValueError on a bad value."""
    cleaned: dict[str, Any] = {}
    for part in PARTS:
        what, value = RESTAURANT_WORDS[part], data.get(part)
        if part in LINES:
            if value is None:
                value = []
            if not isinstance(value, list | tuple) or not all(isinstance(text, str) for text in value):
                raise ValueError(f"the restaurant's {what} is a list of lines")
            # a line is one line: whatever a paste brought along (tabs, line ends) becomes a space
            lines = [" ".join(text.split()) for text in value]
            while lines and not lines[0]:
                lines.pop(0)
            while lines and not lines[-1]:
                lines.pop()
            if len(lines) > RESTAURANT_LINES_MAX:
                raise ValueError(f"the restaurant's {what} is at most {RESTAURANT_LINES_MAX} lines")
            if any(len(text) > RESTAURANT_LINE_MAX for text in lines):
                raise ValueError(f"a line of the restaurant's {what} is at most {RESTAURANT_LINE_MAX} characters")
            cleaned[part] = lines
        else:
            if value is None:
                value = ""
            if not isinstance(value, str):
                raise ValueError(f"the restaurant's {what} is text")
            text = " ".join(value.split())
            if len(text) > RESTAURANT_LINE_MAX:
                raise ValueError(f"the restaurant's {what} is at most {RESTAURANT_LINE_MAX} characters")
            cleaned[part] = text
    return {**cleaned, "saved": True}
