"""What is known of the customer at a number (`pos.api.customers`, docs/customers.md), a past order's dishes
to ring in again, and the calls recorded with an order."""

from __future__ import annotations

from typing import NotRequired, TypedDict

from . import Money, Number
from .order import DishRequest


class CardDish(TypedDict):
    qty: int
    item: str


class CardOrder(TypedDict):
    order_id: str
    opened_ms: int | None
    order_no: int | None
    status: str
    channel: str
    total: Money
    items: list[CardDish]


class CardBefore(TypedDict):
    """What the restaurant knew of them before this POS (docs/customer-list.md)."""

    orders: int
    first_ms: int | None
    last_ms: int | None


class CustomerCard(TypedDict):
    """`GET /customers/lookup`. To a screen nobody is signed in on, `phone`, `known`, `name` and `tags`
    alone: enough to greet the caller. The rest is said to a screen somebody signed in on."""

    phone: str
    known: bool
    name: str
    tags: list[str]
    note: NotRequired[str]
    orders: NotRequired[int]
    first_ms: NotRequired[int | None]
    last_ms: NotRequired[int | None]
    recent: NotRequired[list[CardOrder]]
    address: NotRequired[str]
    address_note: NotRequired[str]
    email: NotRequired[str]
    before: NotRequired[CardBefore | None]
    points: NotRequired[int | None]
    back_due: NotRequired[int]
    back_away: NotRequired[int | None]
    first_due: NotRequired[int]


class CustomerTags(TypedDict):
    """`GET /customers/tags`."""

    phone: str
    tags: list[str]


class NumberMatch(TypedDict):
    phone: str
    name: str


NumbersMatched = TypedDict(
    "NumbersMatched",
    {
        "typed": str,
        "from": int,  # how many digits it takes before there is a list
        "most": int,
        "matches": list[NumberMatch],
    },
)
"""`POST /customers/match`."""


class CustomerNote(TypedDict):
    """`PUT /customers/{phone}`: the line as it is kept now."""

    phone: str
    note: str
    max: int


class AgainLine(TypedDict):
    item: str
    qty: int
    note: str
    request: DishRequest
    unit_price: Number
    was: Number | None  # what one cost then
    course: NotRequired[str]  # only for a dish the menu serves in a course today: that course's id


class AgainMissing(TypedDict):
    item: str
    qty: int
    why: str


class SameAgain(TypedDict):
    """`GET /orders/{order_id}/again`."""

    order_id: str
    lines: list[AgainLine]
    missing: list[AgainMissing]


class RecordedCall(TypedDict):
    id: str
    direction: str
    started_ms: int
    seconds: int | None
    stereo: bool
    extension: str
    opened: bool  # the order was opened during it


class OrderCalls(TypedDict):
    """`GET /orders/{order_id}/calls`."""

    order_id: str
    phone: str
    linked: bool
    problem: str | None
    calls: list[RecordedCall]


__all__ = ["CardOrder", "CustomerCard", "CustomerNote", "CustomerTags", "NumbersMatched", "OrderCalls", "SameAgain"]
