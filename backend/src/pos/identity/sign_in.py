"""How a screen takes who is at it: two settings of the location (`pin_entry`, `presence`).

`pin_entry`: whether a screen sends a PIN the moment its last digit is typed, or waits for OK. `presence`:
hands-free switching, whether a face recognised or a tag read while someone is signed in switches the screen
to that person, and how long the camera may go without seeing the person signed in by face before the
screen signs them out. The screens alone follow both: the hub checks a PIN the same either way.
`pos.settings` keeps them; this checks what a manager may set.
"""

from __future__ import annotations

from collections.abc import Mapping
from typing import Any

AWAY_MAX = 3600
DEFAULT_PIN_ENTRY: dict[str, Any] = {"auto_confirm": True}
"""The `pin_entry` setting to start with. On, as the sign-in pad always sent a PIN on its fourth digit: off is for a
house that wants an OK first."""
DEFAULT_PRESENCE: dict[str, Any] = {"switch": True, "away_seconds": 60}
"""The `presence` setting to start with."""


def clean_pin_entry(data: Mapping[str, Any]) -> dict[str, Any]:
    """How a PIN is taken, as the app may set it, checked: `auto_confirm`, whether a screen sends a PIN on
    its last digit. Raises ValueError on a bad value."""
    auto_confirm = data.get("auto_confirm", DEFAULT_PIN_ENTRY["auto_confirm"])
    if not isinstance(auto_confirm, bool):
        raise ValueError("auto_confirm must be true or false")
    return {"auto_confirm": auto_confirm}


def clean_presence(data: Mapping[str, Any]) -> dict[str, Any]:
    """The hands-free switching settings as the app may set them: `switch` on or off, `away_seconds` 0 (never)
    to an hour. Raises ValueError on a bad value."""
    switch = data.get("switch", True)
    if not isinstance(switch, bool):
        raise ValueError("switch must be true or false")
    away = data.get("away_seconds", 60)
    if isinstance(away, bool) or not isinstance(away, int | float) or away != int(away):
        raise ValueError("away_seconds must be a whole number of seconds")
    if not 0 <= away <= AWAY_MAX:
        raise ValueError(f"away_seconds is 0 (never) to {AWAY_MAX}")
    return {"switch": switch, "away_seconds": int(away)}
