"""`GET /reports/waste`: the waste log of a span of days added up, as `pos.waste.WasteLog.report` does it
(docs/waste-log.md). It reads no order: the waste log is words beside the sales.
"""

from __future__ import annotations

from typing import TypedDict

from . import Money


class WasteTotal(TypedDict):
    """What some entries come to. The ones struck out are in none of it."""

    entries: int
    count: int  # how many things
    value: Money  # what they would have sold for, as far as they have a price
    unpriced: int  # how many of them have none


class WasteOfDay(WasteTotal):
    day: str  # "2026-11-16"


class WasteOfReason(WasteTotal):
    name: str


class WasteOfDish(WasteTotal):
    name: str  # as it was last written
    item: str | None  # its code on the menu; null for something typed
    typed: bool


# (`from` is a word of the language, so this one is written the other way)
WasteReport = TypedDict(
    "WasteReport",
    {
        "from": str,
        "to": str,
        "total": WasteTotal,
        "struck": int,  # how many entries of those days were struck out
        "days": list[WasteOfDay],  # every day of the span, in order
        "reasons": list[WasteOfReason],  # what cost the most first, as the dishes
        "dishes": list[WasteOfDish],
        "max_days": int,
        "now_ms": int,
    },
)


class WasteLimits(TypedDict):
    reasons: int  # how many
    reason: int  # how long one may be


class WasteReasonsKept(TypedDict):
    """`GET` and `PUT /settings/waste`: why food goes into the waste log, with what the list is held to."""

    reasons: list[str]
    limits: WasteLimits


__all__ = ["WasteReasonsKept", "WasteReport"]
