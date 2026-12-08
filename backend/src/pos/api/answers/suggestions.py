"""`GET /reports/suggestions`: the suggestions taken in a span of days, as `pos.orders.suggested` reads them
off the sales (docs/goes-with.md).
"""

from __future__ import annotations

from typing import TypedDict

from . import Money


class _Taken(TypedDict):
    """How many suggested dishes were sold, and what they came to at their price."""

    taken: int
    amount: Money


class SuggestionAdded(_Taken):
    """A dish taken with another, or one that dish suggests today and nobody took."""

    item: str  # its code on the menu; its name as sold for a dish with none
    name: str


class SuggestingDish(_Taken):
    """A dish something was taken with, or one that suggests something and was sold with nothing taken."""

    item: str
    name: str
    sold: int  # how many of it went out in those days, with or without anything
    added: list[SuggestionAdded]  # the ones taken, the most first, then what nobody took


class SuggestionStaff(_Taken):
    """Who rang the suggested dishes in."""

    staff_id: str | None  # null where the dish says only a name
    name: str


# (`from` is a word of the language, so this one is written the other way)
SuggestionsTaken = TypedDict(
    "SuggestionsTaken",
    {
        "from": str,  # the first day of service, "2026-11-16"
        "to": str,
        "days": int,
        "running": bool,  # one of those days is not over yet
        "taken": int,
        "amount": Money,
        "dishes": list[SuggestingDish],  # the one that brought the most first
        "staff": list[SuggestionStaff],  # the most first
        "now_ms": int,
        "max_days": int,
    },
)


__all__ = ["SuggestionsTaken"]
