"""What the location has chosen about Shipday: a setting (`shipday`).

Whether what Shipday says of a delivery moves its check on the POS (`moves_checks`, read by `follow`),
whether a check marked Ready tells Shipday its delivery is ready for pickup (`tells_ready`, read by
`ready`), and what Shipday is told of the restaurant with a delivery the POS sends it (`pickup_name`,
`pickup_address`, read by `send`). `pos.settings` keeps it; this checks what a manager may set.
"""

from __future__ import annotations

from collections.abc import Mapping
from typing import Any

SHIPDAY_NAME_MAX = 80
SHIPDAY_ADDRESS_MAX = 200
"""The address Shipday is told drivers collect at: as long as an order's address may be, and as the
restaurant's own address for the delivery fee (`pos.orders.delivery_fee.ORIGIN_MAX`), which stands in for it."""
DEFAULT_SHIPDAY: dict[str, Any] = {"moves_checks": True, "tells_ready": True, "pickup_name": "", "pickup_address": ""}
"""The `shipday` setting to start with. Both on: the restaurant chose that Shipday moves the check, and that a check
marked Ready tells Shipday its delivery is ready for pickup (2026-11-28). Nothing happens without a key. The pickup
name and address are what Shipday is told of the restaurant with a delivery the POS sends it; empty to start, when
the hub's own name and the delivery fee's address stand in (pos.api.shipday)."""


def clean_shipday(data: Mapping[str, Any], was: Mapping[str, Any] | None = None) -> dict[str, Any]:
    """The Shipday setting as the app may set it, checked: `moves_checks`, whether a delivery picked up or
    delivered in Shipday takes its check Out or Delivered on the POS; `tells_ready`, whether a delivery's
    check marked Ready on the POS tells Shipday it is ready for pickup; and `pickup_name` and
    `pickup_address`, what Shipday is told of the restaurant with a delivery the POS sends it. One that
    `data` does not name (or names as None) stays as it stands (`was`): an app from before a part was added
    sends the ones it knows. Raises ValueError on a bad value."""
    stands = {**DEFAULT_SHIPDAY, **(was or {})}
    cleaned: dict[str, Any] = {}
    for name in ("moves_checks", "tells_ready"):
        value = data.get(name)
        if value is None:
            value = stands[name]
        if not isinstance(value, bool):
            raise ValueError(f"{name} must be true or false")
        cleaned[name] = value
    # what Shipday is told of the restaurant with a delivery the POS sends it: one line each, empty for
    # "as the hub knows it"
    for name, most in (("pickup_name", SHIPDAY_NAME_MAX), ("pickup_address", SHIPDAY_ADDRESS_MAX)):
        value = data.get(name)
        if value is None:
            value = stands[name]
        if not isinstance(value, str):
            raise ValueError(f"{name} must be text")
        value = " ".join(value.split())
        if len(value) > most:
            raise ValueError(f"{name} is longer than {most} letters")
        cleaned[name] = value
    return cleaned
