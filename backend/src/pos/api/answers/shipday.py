"""The deliveries Shipday has, as the Deliveries screen is told them (`pos.api.shipday`, docs/shipday.md):
the board, and what came of each thing a person asked of Shipday there, which answers the board again."""

from __future__ import annotations

from typing import Literal, TypedDict

from . import Money


class ShipdayDriverOn(TypedDict):
    """The driver a delivery is with."""

    id: int
    name: str
    phone: str


class ShipdayDriver(ShipdayDriverOn):
    on_shift: bool
    active: bool
    orders: int  # how many deliveries they have now


class ShipdayCheck(TypedDict):
    """The check of the POS a delivery is: enough to name it and open it. `by` is how the two were matched."""

    order_id: str
    order_no: int | None
    status: str
    stage: str
    by: str


class ShipdayDelivery(TypedDict):
    """A delivery as Shipday says it. A moment Shipday did not say is null, and so is an amount."""

    id: int
    number: str
    state: str  # Shipday's own word, or UNKNOWN, or GONE for one that left its list
    name: str
    address: str
    phone: str
    driver: ShipdayDriverOn | None
    placed_ms: int | None
    due_ms: int | None
    assigned_ms: int | None
    started_ms: int | None
    picked_up_ms: int | None
    arrived_ms: int | None
    delivered_ms: int | None
    eta_ms: int | None
    eta_said: str  # a time Shipday wrote with no day, handed on as written
    total: Money | None
    fee: Money | None
    tip: Money | None
    payment: str
    items: int
    note: str
    tracking: str
    scheduled: bool
    pos: ShipdayCheck | None
    steps: list[str]  # the states a person can mark it from here
    ready_ms: int | None  # when Shipday was told it is ready for pickup
    can_ready: bool


class ShipdayEnded(ShipdayDelivery):
    ended_ms: int


class ShipdayTrouble(TypedDict):
    since_ms: int
    reason: str
    said: str


class ShipdayUnsent(TypedDict):
    """A delivery taken at the POS that Shipday does not have yet, and why it cannot be sent where it cannot."""

    order_id: str
    order_no: int | None
    name: str
    address: str
    phone: str
    promised_ms: int | None
    total: Money
    due: Money
    items: int
    why: str | None


class ShipdayPickup(TypedDict):
    name: str
    address: str


class ShipdayDeliveries(TypedDict):
    """`GET /shipday`."""

    on: bool
    read: bool
    trouble: ShipdayTrouble | None
    eta: str
    can: list[str]
    orders: list[ShipdayDelivery]
    done: list[ShipdayEnded]
    drivers: list[ShipdayDriver]
    moves_checks: bool
    tells_ready: bool
    ready_marks: bool
    unsent: list[ShipdayUnsent]
    pickup: ShipdayPickup


class ShipdayAsked(TypedDict):
    """`POST /shipday/ask`: whether Shipday was asked now and answered, and the board as it then is."""

    asked: bool
    answered: bool
    reason: str | None
    said: str
    soon: bool
    shipday: ShipdayDeliveries


class ShipdayDone(TypedDict):
    """What came of giving a delivery to a driver, taking it back, or marking it: `done` (Shipday has it so,
    as far as it said or its list shows), whether anything was `sent`, whether its list `shown` it, and why
    not (`reason`, the hub's word; `said`, what went wrong in a sentence; `told`, Shipday's own words)."""

    done: bool
    sent: bool
    shown: bool
    reason: str | None
    said: str
    told: str
    shipday: ShipdayDeliveries


class ShipdayReadied(ShipdayDone):
    """`POST /shipday/orders/{order_id}/ready`: and whether the check was marked Ready by it."""

    check: Literal["ready"] | None


class ShipdaySend(ShipdayDone):
    """`POST /shipday/send`: and Shipday's own id of the delivery, where known, and the number it went under."""

    id: int | None
    number: str


class ShipdayKept(TypedDict):
    """`GET` and `PUT /settings/shipday`: what is kept, what Shipday would be told of the restaurant as it
    stands (`pickup`), and what stands in for what is left empty (`pickup_default`)."""

    moves_checks: bool
    tells_ready: bool
    pickup_name: str
    pickup_address: str
    pickup: ShipdayPickup
    pickup_default: ShipdayPickup


__all__ = ["ShipdayAsked", "ShipdayDeliveries", "ShipdayDone", "ShipdayKept", "ShipdayReadied", "ShipdaySend"]
