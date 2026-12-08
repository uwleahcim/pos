"""The waste log (`pos.api.waste`, `pos.waste`, docs/waste-log.md): a day of it as the screens write and
read it, and `GET /reports/waste`, a span of days added up as `pos.waste.WasteLog.report` does it. It reads
no order: the waste log is words beside the sales.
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


class WasteEntry(TypedDict):
    """Food that was wasted, as somebody wrote it down (`pos.waste.Entry`): what `POST /waste` and `POST
    /waste/{entry_id}/strike` answer."""

    id: str
    at_ms: int
    day: str  # the day of service
    name: str
    qty: int
    reason: str
    item: str | None  # its code on the menu; null for something typed
    variant_id: str | None
    each: Money | None  # the menu's price of one then; null for something typed or a dish with no price
    value: Money | None
    note: str
    by_id: str
    by: str
    struck_ms: int | None
    struck_by: str


class WasteEntryLimits(TypedDict):
    """What an entry is held to."""

    name: int  # how long
    note: int
    qty: int  # how many at most


class WasteDay(TypedDict):
    """`GET /waste`: one day of the waste log."""

    day: str
    today: bool
    entries: list[WasteEntry]  # the newest first, the struck ones among them
    total: WasteTotal  # what the ones that stand come to
    now_ms: int
    reasons: list[str]
    limits: WasteEntryLimits


__all__ = ["WasteDay", "WasteEntry", "WasteReasonsKept", "WasteReport"]
