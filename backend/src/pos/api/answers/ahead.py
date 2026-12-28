"""`GET /orders/ahead` and `GET /orders/ahead/prep`: the orders still to come by the day each is for
(`pos.orders.ahead.orders_ahead`), and what a day of them needs made (`pos.printing.prep.prep_list`).

The two name an order in nearly the same words and are declared apart, since each says only what its page
shows: the list says the money and how to reach the customer, the prep list neither.
"""

from __future__ import annotations

from typing import Literal, NotRequired, TypedDict

from . import Money

Handover = Literal["pickup", "delivery"]
"""How an order leaves: the customer comes for it, or it is brought to an address."""


class AheadItem(TypedDict):
    """A dish on an order ahead, by name, over all the lines that hold it."""

    name: str
    qty: int


class AheadOrder(TypedDict):
    """An order still to come: who and when, how it leaves, what is on it, and the money."""

    order_id: str
    order_no: int | None
    customer_name: str
    phone: str
    channel: str
    promised_ms: int  # the time the customer named
    quoted_minutes: int  # 0: none was quoted
    guests: int | None  # how many an event is for
    handover: Handover | None
    address: str
    event_note: str
    status: Literal["open", "closed"]  # a closed one is on the list while its time is still ahead
    stage: str
    dishes: int
    unsent: int  # dishes nobody sent: no ticket prints for them when the order's time comes
    items: list[AheadItem]
    total: Money  # as the order's check reckons it at this moment, like `paid` and `due`
    paid: Money
    due: Money
    opened_ms: int | None


class AheadDay(TypedDict):
    """A day of service and the orders that are for it, the earliest first, added up."""

    day: str  # YYYY-MM-DD
    orders: list[AheadOrder]
    count: int
    guests: int
    unsent: int  # orders with a dish nobody sent
    total: Money
    paid: Money
    due: Money


class OrdersAhead(TypedDict):
    today: str  # the day of service that is running, YYYY-MM-DD
    days: list[AheadDay]  # the earliest first; a day nothing is for is not there
    left_open: NotRequired[int]  # `recent`: how many open checks of any kind are older (`pos.orders.left_open`)


class PrepWay(TypedDict):
    """How many of a row are wanted some other way than plain, and which way."""

    qty: int
    choices: list[str]  # the choices the dish's own station reads
    depths: list[int]  # for each of `choices`: 1 for a choice of a choice
    note: str


class PrepRow(TypedDict):
    """A dish a station makes for the day's orders, over all of them."""

    label: str  # as the station's ticket words it
    header: str  # the combination it is a part of; "" for a dish of its own
    qty: int
    first_ms: int  # the earliest time an order with it is for
    ways: list[PrepWay]


class PrepStation(TypedDict):
    station: str | None  # its code; null: the dishes no station cooks
    name: str
    rows: list[PrepRow]


class PrepOrder(TypedDict):
    """One of the day's orders, as the top of the prep list names it."""

    order_id: str
    order_no: int | None
    customer_name: str
    channel: str
    promised_ms: int
    guests: int | None
    handover: Handover | None
    dishes: int
    unsent: int  # dishes of it nobody sent to the kitchen yet


class PrepList(TypedDict):
    day: str  # the day of service it is for, YYYY-MM-DD
    today: str  # the one that is running
    orders: list[PrepOrder]  # the earliest first
    count: int
    guests: int
    dishes: int  # what was rung in, a platter once
    unsent: int  # how many of those nobody sent
    stations: list[PrepStation]  # the stations that cook for them, in the order the menu lists its stations


__all__ = ["OrdersAhead", "PrepList"]
