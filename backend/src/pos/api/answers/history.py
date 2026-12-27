"""A check's history (`GET /orders/{order_id}/history`, docs/check-history.md): the check it is of, and
every step its log keeps, oldest first.

A step is one of the shapes below, told apart by its `what`. All of them say who did it, at which screen
and when (`_Step`); each kind then says its own. A history says what the log holds, so where a step repeats
a value a screen wrote (what a field was and is now, a dish's note, the fields a check was opened with) it
passes that on as the log holds it, of whatever kind: a log from before the door may hold a table that is a
list (docs/operations.md, "A log from before the door"). Those are declared `Any`, and a screen reads them
as words. What the hub works out itself (a dish's name, a count, a time) is of the kind declared."""

from __future__ import annotations

from typing import Annotated, Any, Literal, NotRequired, TypedDict

from pydantic import Field

from . import Money
from .order import DeliveryFee


class HistoryOrder(TypedDict):
    """The check a history is of. What it is called by is said where it can be read, as a report says it
    (`pos.api.old_logs.field`)."""

    order_id: str
    status: Literal["open", "closed", "void"]
    table: str | int | None
    order_no: int | None
    customer_name: str
    tab: NotRequired[bool]  # there and true for a bar tab, which is called by its name
    order_type: str
    server: str
    guests: int | None
    opened_ms: int | None
    merged_into: str | None


class _Step(TypedDict):
    op_id: str
    at_ms: int
    device: str
    by: str  # "" where nobody is named
    by_id: str | None
    approved_by: str  # the manager behind it by name, "" where none was asked
    offline: bool
    photo: str | None  # the audit photo taken with it, by its id


class StepOpened(_Step):
    what: Literal["opened"]
    fields: dict[str, Any]  # what the check said of itself, as the log holds it


class StepMoved(_Step):
    """A field whose change has a name of its own: what it was and what it is now, as the log holds them."""

    what: Literal["table", "server", "guests", "promised", "quoted", "split", "driver"]
    was: Any
    now: Any


class StepGuestsCounted(_Step):
    """Somebody said that the guests are there which the check already counted (`pos.orders.party`)."""

    what: Literal["guests_counted"]
    now: Any


class StepStage(_Step):
    what: Literal["stage"]
    was: Any
    now: Any
    delivery: NotRequired[bool]  # there and true where the order is brought, not picked up
    driver: NotRequired[Any]  # who it left with, where it now is `out`


class StepMerged(_Step):
    what: Literal["merged"]
    other: str
    other_table: Any


class StepField(_Step):
    what: Literal["field"]
    field: str
    was: Any
    now: Any
    catering: NotRequired[bool]  # of an `event_note`: whether it is about an event or for the driver


class StepTaxExempt(_Step):
    what: Literal["tax_exempt"]
    organisation: str
    certificate: str


class StepTaxExemptRemoved(_Step):
    what: Literal["tax_exempt_removed"]
    organisation: str


class StepBagItem(TypedDict):
    name: str
    qty: int


class StepBag(_Step):
    what: Literal["bag"]
    items: list[StepBagItem]
    changed: bool


class StepBagNames(_Step):
    """The names of a to-go order's bags, by the bag's number in words."""

    what: Literal["bag_names"]
    was: dict[str, str]
    now: dict[str, str]


class StepDeliveryFee(_Step):
    what: Literal["delivery_fee"]
    now: DeliveryFee | None
    was: DeliveryFee | None


class StepShipday(_Step):
    what: Literal["shipday"]
    state: str
    said_ms: Any


class StepShipdayReady(_Step):
    what: Literal["shipday_ready"]
    auto: bool
    told_ms: Any


class StepShipdaySent(_Step):
    what: Literal["shipday_sent"]
    number: str
    sent_ms: Any
    found: bool


class _StepDish(_Step):
    line_id: str
    dish: str
    options: list[str]
    qty: int
    seat: int | None
    bag: NotRequired[int | None]  # of a to-go order, whose dish is in a bag and on no seat
    course: Any  # the course by name, or as the log holds it where no course is called that
    note: Any
    unit_price: str  # "" for a dish with no price that can be read


class StepAdded(_StepDish):
    what: Literal["added"]
    changed: bool


class StepMovedIn(_StepDish):
    what: Literal["moved_in"]
    other: Any
    other_table: Any
    other_tab: NotRequired[Any]
    sent: bool
    rung_by: str


class StepLineChange(TypedDict):
    field: str
    was: Any
    now: Any


class StepChanged(_Step):
    what: Literal["changed"]
    line_id: str
    dish: str
    changes: list[StepLineChange]


class StepVoided(_Step):
    what: Literal["voided"]
    line_id: str
    dish: str
    qty: int
    reason: str


class StepTakenOff(_Step):
    what: Literal["taken_off"]
    line_id: str
    dish: str
    qty: int


class StepMovedOut(_Step):
    what: Literal["moved_out"]
    line_id: str
    dish: str
    qty: int
    other: Any
    other_table: Any


class StepSentDish(TypedDict):
    dish: str
    qty: int


class StepSent(_Step):
    what: Literal["sent"]
    course: Any
    dishes: list[StepSentDish]
    held_back: list[StepSentDish]


class StepClosed(_Step):
    """The check was closed. With money owed it says how much and why, and `approved_by` is the manager
    (pos.orders.unpaid)."""

    what: Literal["closed"]
    owed: NotRequired[Money]
    reason: NotRequired[str]


class StepAfter(TypedDict):
    """The step that landed on a closed check, of a check the hub opened again by itself."""

    op_id: str
    what: str  # added | moved_in | changed | sent | charge | discount_removed, as the steps above
    by: str  # "" where nobody is named
    by_id: str | None
    device: str
    dish: NotRequired[str]  # of a dish rung in, brought over or made more of
    qty: NotRequired[int]


class StepReopened(_Step):
    """A closed check was opened again: by a manager (`approved_by`), or by the hub itself (`by` is "Hub")
    because something landed on it, which is then said (`after`; pos.orders.closed)."""

    what: Literal["reopened"]
    after: NotRequired[StepAfter]


class StepVoidedCheck(_Step):
    what: Literal["voided_check"]
    reason: str


class StepDiscount(_Step):
    what: Literal["discount"]
    name: str
    kind: str
    value: str
    dish: str | None
    note: str
    carried: bool
    points: NotRequired[int]  # of one that spends a guest's points: how many


class StepDiscountRemoved(_Step):
    what: Literal["discount_removed"]
    name: str
    dish: str | None
    points: NotRequired[int]


class StepCharge(_Step):
    what: Literal["charge"]
    name: str
    kind: str
    value: str


class StepChargeRemoved(_Step):
    what: Literal["charge_removed"]
    name: str


class StepPaid(_Step):
    what: Literal["paid"]
    method: str
    amount: str  # as it was given ("7"): the log keeps the words
    tendered: str | None
    check: int | None
    note: str


class StepAllergy(_Step):
    what: Literal["allergy"]
    seat: int | None
    bag: NotRequired[int | None]
    allergens: list[str]
    note: str


class StepAllergyCleared(_Step):
    what: Literal["allergy_cleared"]
    seat: int | None
    bag: NotRequired[int | None]


HistoryStep = Annotated[
    StepOpened
    | StepMoved
    | StepGuestsCounted
    | StepStage
    | StepMerged
    | StepField
    | StepTaxExempt
    | StepTaxExemptRemoved
    | StepBag
    | StepBagNames
    | StepDeliveryFee
    | StepShipday
    | StepShipdayReady
    | StepShipdaySent
    | StepAdded
    | StepMovedIn
    | StepChanged
    | StepVoided
    | StepTakenOff
    | StepMovedOut
    | StepSent
    | StepClosed
    | StepReopened
    | StepVoidedCheck
    | StepDiscount
    | StepDiscountRemoved
    | StepCharge
    | StepChargeRemoved
    | StepPaid
    | StepAllergy
    | StepAllergyCleared,
    Field(discriminator="what"),
]
"""One thing that happened to a check: one of these, by its `what`."""


class History(TypedDict):
    order: HistoryOrder
    steps: list[HistoryStep]


__all__ = ["History", "HistoryStep"]
