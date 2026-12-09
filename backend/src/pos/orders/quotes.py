"""How long a to-go order is promised in, and the rush: two settings of the location (`quotes`, `rush`).

`quotes`: the minutes each channel promises, which channels may pay at pickup, what makes an order a big one
and how much later it is promised, and the time buttons a to-go order offers between ASAP and Later.
`rush`: the kitchen is behind tonight, and every quote made from now on is so many minutes longer, until
the night is over. `pos.settings` says more of each, and keeps them.

The terminals quote: the hub checks what a manager may set (`clean_quotes`, `clean_rush`) and says which
rush is running (`rush_now`).
"""

from __future__ import annotations

from collections.abc import Mapping
from typing import Any

from ..cleaning import whole

CHANNELS = ("counter", "phone", "online", "delivery", "catering")
RUSH_MAX = 120
"""The most minutes a rush can add to a quote: past two hours the kitchen is closed, not busy."""
BIG_ORDER_DISHES_MAX = 500
BIG_ORDER_MINUTES_MAX = 240
PRESETS_MAX = 4
"""The most time buttons a to-go order offers between ASAP and Later: a phone's row holds no more."""
PRESET_MINUTES_MAX = 24 * 60
DEFAULT_QUOTES: dict[str, Any] = {
    # For catering the minutes are how long before its time the kitchen gets the ticket: an order for an
    # event always names its time.
    "minutes": {"counter": 15, "phone": 20, "online": 25, "delivery": 45, "catering": 60},
    "pay_at_pickup": ["phone"],
    "big_orders": {"dishes": 0, "minutes": 0},
    "presets": [15, 30, 60],
}
"""The `quotes` setting to start with."""
DEFAULT_RUSH: dict[str, Any] = {"minutes": 0, "until": 0, "by": ""}
"""The `rush` setting to start with."""


def clean_quotes(data: Mapping[str, Any]) -> dict[str, Any]:
    """The quote settings as the app may set them, checked. Raises ValueError on a bad value."""
    minutes = data.get("minutes") or {}
    if not isinstance(minutes, Mapping):
        raise ValueError("minutes must map a channel to minutes")
    out: dict[str, Any] = {"minutes": {}, "pay_at_pickup": []}
    for channel, value in minutes.items():
        if channel not in CHANNELS:
            raise ValueError(f"unknown channel {channel!r}; one of {', '.join(CHANNELS)}")
        try:
            number = int(value)
        except (TypeError, ValueError) as err:
            raise ValueError(f"minutes for {channel} must be a whole number") from err
        if not 0 <= number <= 24 * 60:
            raise ValueError(f"minutes for {channel} must be between 0 and a day")
        out["minutes"][channel] = number
    pay = data.get("pay_at_pickup", [])
    if not isinstance(pay, list | tuple):
        raise ValueError("pay_at_pickup must list channels")
    for channel in pay:
        if channel not in CHANNELS:
            raise ValueError(f"unknown channel {channel!r} in pay_at_pickup")
    out["pay_at_pickup"] = sorted(set(pay))
    big = data.get("big_orders") or {}
    if not isinstance(big, Mapping):
        raise ValueError("big_orders is how many dishes make a big order and the minutes it adds")
    out["big_orders"] = {
        "dishes": whole(big.get("dishes", 0), "the dishes that make a big order", BIG_ORDER_DISHES_MAX),
        "minutes": whole(big.get("minutes", 0), "the minutes a big order adds", BIG_ORDER_MINUTES_MAX),
    }
    out["presets"] = clean_presets(data.get("presets", DEFAULT_QUOTES["presets"]))
    return out


def clean_presets(presets: Any) -> list[int]:
    """The time buttons of a to-go order, checked: whole minutes from now, each once, the soonest first.
    Raises ValueError on a bad value."""
    if not isinstance(presets, list | tuple):
        raise ValueError("presets must list minutes")
    out: set[int] = set()
    for value in presets:
        minutes = whole(value, "the minutes of a time button", PRESET_MINUTES_MAX)
        if minutes == 0:
            raise ValueError("a time button is 1 minute to a day from now")
        out.add(minutes)
    if len(out) > PRESETS_MAX:
        raise ValueError(f"at most {PRESETS_MAX} time buttons")
    return sorted(out)


def clean_rush(data: Mapping[str, Any]) -> dict[str, Any]:
    """The rush as a manager may set it: `minutes` added to every new quote, 0 to take it off. Raises
    ValueError on a bad value. When it ends and who set it are the hub's to say."""
    return {"minutes": whole(data.get("minutes", 0), "the rush minutes", RUSH_MAX)}


def rush_now(stored: Mapping[str, Any], now_ms: int) -> dict[str, Any] | None:
    """The rush that is running at `now_ms`, as the terminals read it, or None: none was set, it was taken
    off, or the night it was set for is over."""
    minutes, until = stored.get("minutes"), stored.get("until")
    if not isinstance(minutes, int) or not isinstance(until, int) or minutes <= 0 or until <= now_ms:
        return None
    return {"minutes": minutes, "until": until, "by": str(stored.get("by") or "")}
