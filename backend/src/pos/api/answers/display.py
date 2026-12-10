"""What a guest display shows (`pos.api.guest_display`, docs/guest-display.md). An amount here is written
for a guest to read, as a bill prints it: "1,250.00", with the comma. It is words, not `Money`."""

from __future__ import annotations

from typing import Literal, NotRequired, TypedDict

from . import Money


class ShownNote(TypedDict):
    text: str
    depth: int  # how far in it is written under its dish


class ShownLine(TypedDict):
    qty: int
    name: str
    amount: str
    notes: list[ShownNote]


class ShownSum(TypedDict):
    label: str
    amount: str


class TipRow(TypedDict):
    percent: int | None  # null for a suggestion in dollars, and for a round-up
    round_up: NotRequired[int]  # a round-up only: 1, 5 or 10, the tip takes the total up to the next multiple
    to: NotRequired[str]  # a round-up only: the total with the tip ("45.00")
    amount: str


class TipsSuggested(TypedDict):
    base: Literal["before_tax", "after_tax"]
    of: str
    rows: list[TipRow]
    tap: bool
    no_tip: bool


class TipChosen(TypedDict):
    amount: str | None  # null: the guest tapped "No tip"


class ShownOrder(TypedDict):
    order_id: str
    where: str
    detail: str
    lines: list[ShownLine]
    sums: list[ShownSum]
    total: str
    paid: list[ShownSum]
    due: str | None
    paid_in_full: bool
    tips: TipsSuggested | None
    tip: TipChosen | None


class ShownGuest(TypedDict):
    name: str
    back: bool  # they were here before


class ShownLeft(TypedDict):
    """The order the screen had open before this one, for a display that thanks its guest."""

    order_id: str
    paid_in_full: bool
    name: str


class GuestDisplay(TypedDict):
    """`GET /guest-display`."""

    of: str
    known: bool
    head: list[str]
    showing: str | None
    order: ShownOrder | None
    guest: ShownGuest | None
    left: ShownLeft | None


class TipTapped(TypedDict):
    """`POST /guest-display/tip`: the order as that display shows it now."""

    order: ShownOrder | None


class DisplayHeard(TypedDict):
    device: str
    of: str  # "" for one not heard from
    seen_ms: int | None
    own: bool  # it has tip rules of its own


class Displays(TypedDict):
    """`GET /guest-display/displays`."""

    displays: list[DisplayHeard]


class ShowingSaid(TypedDict):
    """`POST /guest-display/showing`: what the hub now holds for that screen."""

    device: str
    order_id: str | None


class TipRules(TypedDict):
    """What a guest display suggests as a tip (`pos.guest_display.clean_guest_display`)."""

    tips: bool
    tip_percents: list[int]
    tip_round_ups: list[int]  # 1, 5, 10: round the total up to the next whole dollar, $5, $10
    tip_base: str  # before_tax | after_tax
    tip_tap: bool
    no_tip: bool
    small_under: Money  # a check under this suggests amounts, not percentages; "0.00" for never
    small_amounts: list[Money]


class GuestDisplayKept(TipRules):
    """`GET` and `PUT /settings/guest_display`: the location's rules, and the displays with rules of their
    own, by name."""

    devices: dict[str, TipRules]


__all__ = ["Displays", "GuestDisplay", "GuestDisplayKept", "ShowingSaid", "TipTapped"]
