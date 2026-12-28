"""An order as its log replays it (`pos.sync.oplog.OrderState.snapshot`): `GET /orders/{order_id}`, the
order in `GET /orders/last`, and each order of `GET /orders`, whole or `brief`.

Much of an order is what its screens wrote, passed on as they wrote it: the hub checks who may write and
what a dish costs, and reads a log that holds anything without failing. So the types here say what the
hub's own writers and a screen built from this repository put there. Where a value is a screen's word
alone, its comment says so."""

from __future__ import annotations

from typing import Any, Literal, NotRequired, TypedDict

from . import Approver, Money, Number
from .check import CheckSplit

# --- the order's fields ----------------------------------------------------------------------------------


class OrderTaxExempt(TypedDict):
    """A check a manager marked exempt from sales tax (docs/tax-exempt.md). Only the hub writes it."""

    organisation: str
    certificate: str
    by: str
    by_id: str | None
    at_ms: int
    approved_by: Approver


class BagItem(TypedDict):
    id: str
    name: str
    qty: int


class Bag(TypedDict):
    """What goes in the bag with a to-go order (docs/bags.md). No items: nothing was wanted."""

    items: list[BagItem]


FeeMeasured = TypedDict(
    "FeeMeasured",
    {"miles": str, "minutes": int, "service": NotRequired[str], "from": NotRequired[str]},
)
"""What the map said of a delivery when its fee was picked (docs/delivery.md). Where the hub measured it
itself: by which `service`, and `from`, the mark of the restaurant's address it measured from. Those two
come together or not at all."""


class DeliveryFee(TypedDict):
    """What a delivery costs the customer, as it was picked when the order was taken. The hub fills it in
    from the band a screen names."""

    by: NotRequired[str | None]  # miles | minutes | custom | online
    up_to: str | None  # null: no fee on purpose, or an amount that was typed
    amount: Money
    taxed: NotRequired[bool]
    measured: NotRequired[FeeMeasured]


class OnlineOrigin(TypedDict):
    """An order that came from the restaurant's website (docs/online-orders.md). Only the hub writes it."""

    source: str
    id: str
    type: str  # pickup | delivery
    payment: NotRequired[str]
    total: NotRequired[str]
    account: NotRequired[str]
    store: NotRequired[str]
    test: NotRequired[bool]
    status: NotRequired[str]  # canceled: the website took the order back


class OldPosOrigin(TypedDict):
    """An order rung on the old DOS POS (docs/old-pos-orders.md): its number there and the business day it
    was read on. Only the hub writes it."""

    number: str
    day: str


class ShipdayState(TypedDict):
    """What Shipday last said of a delivery (docs/shipday.md). Only the hub writes it."""

    id: int
    number: str
    state: str
    at_ms: int


class ShipdayReady(TypedDict):
    id: int
    at_ms: int
    auto: bool


class ShipdaySent(TypedDict):
    id: int | None  # null where Shipday's answer named none
    number: str
    at_ms: int
    found: bool  # the hub read it off Shipday's list: nobody at this hub sent it


class OrderFields(TypedDict, total=False):
    """What is known of the order as a whole: every field of `pos.sync.oplog.ORDER_FIELDS`, each there once
    something wrote it. A field a screen cleared is null or gone."""

    table: str | int  # the table's id on the floor, a string from the app; a screen's word, kept as it came
    guests: int
    guests_guessed: int | None  # how many of them nobody counted (`pos.orders.party`); null once somebody did
    note: str
    order_type: str  # dine_in | takeout | delivery
    server: str
    server_id: str
    ticket_no: Any  # of the first slice: nothing writes it today
    order_no: int  # the hub's number for a to-go order
    customer_name: str | None
    phone: str | None
    email: str
    channel: str  # counter | phone | online | delivery | catering
    promised_at: int | None  # wall-clock ms
    quoted_minutes: int
    for_later: bool
    stage: str  # new | ready | out | picked_up
    locale: str
    split: CheckSplit | None
    merged_into: str
    tab: bool
    tax_exempt: OrderTaxExempt | None
    bag: Bag | None
    event_guests: int | None  # how many a catering order feeds; null once the head count is taken off again
    handover: str  # pickup | delivery
    address: str
    event_note: str
    driver: str | None
    driver_id: str | None
    out_at: int
    delivery_fee: DeliveryFee | None
    cent_rule: str  # how its check rounds to the cent (`pos.money.ROUNDINGS`); only the hub writes it
    online: OnlineOrigin
    old_pos: OldPosOrigin
    shipday: ShipdayState
    shipday_ready: ShipdayReady
    shipday_sent: ShipdaySent
    bag_names: dict[str, str] | None  # a bag's number: what it is called


# --- a dish as it was sold --------------------------------------------------------------------------------


class PricedModifier(TypedDict):
    """A choice on the dish, default or not, in the order a check lists them."""

    group_id: str | None  # null on an online dish read as the website wrote it
    option_id: str | None
    qty: int
    label: str
    kitchen_label: str
    prefix: str | None  # no | extra | side | light
    price: Money
    defaulted: bool
    depth: int
    note: NotRequired[bool]  # true: not a choice but the kitchen note on the dish above it


class OneLanguage(TypedDict):
    """What a ticket prints of a kitchen line when its layout prints dishes another way than both names
    with the Chinese first (one language, or the English first), where that is not the line's own words
    (`pos.menu.kitchen_names`)."""

    label: NotRequired[str]
    labels: NotRequired[list[str]]
    header: NotRequired[str]


class PricedKitchenLine(TypedDict):
    """What one station is told to make of the dish."""

    station: str | None
    qty: int
    text: str
    label: str
    labels: list[str]
    depths: list[int]
    header: str | None
    note: str | None
    hidden: NotRequired[list[list[str]]]  # for each of `labels`, the stations whose tickets leave it off
    # by way (`en` and `zh` alone, `en_zh` both with the English first), the words that way; only on a dish
    # with a Chinese ticket name
    alone: NotRequired[dict[str, OneLanguage]]


class PricedProblem(TypedDict):
    code: str
    message: str
    group_id: str | None
    option_id: str | None
    component_id: str | None


class PricedSnapshot(TypedDict):
    recipe_version: str | None
    resolved_at: str
    engine_version: str


class PricedTyped(TypedDict):
    """What was typed when the dish was rung: its price, and its name for an off-menu dish."""

    price: str
    menu_name: str
    name: NotRequired[str]


class PricedOnline(TypedDict):
    as_written: bool


class PricedOldPos(TypedDict):
    """A dish rung on the old DOS POS (`pos.oldpos.place`): the menu's own price where the old POS charged
    another, or that it was read as the old POS wrote it, under its code there; and what its row on the old
    POS's order said when it went on, by which a row that says something else later is told."""

    menu_price: NotRequired[str]
    as_written: NotRequired[bool]
    code: NotRequired[str]
    rang: NotRequired[str]  # what the old POS has in the dish's row: its code, price and modifiers, in one line


class Priced(TypedDict):
    """The menu's snapshot of a dish at the time of sale (`pos.menu.service.MenuService.priced`), or an
    online dish read as the website wrote it (`pos.online.place`). What it costs to make is never in it."""

    item: str | None
    variant_id: str | None
    entry_id: str | None
    names: dict[str, str]  # by language: en, zh, and its ticket's two: kitchen (English), kitchen_zh
    variant_names: dict[str, str]
    name: str
    unit_price: Number
    tax_class: str
    modifiers: list[PricedModifier]
    kitchen: list[PricedKitchenLine]
    contains: list[str]  # allergens, by code
    problems: list[PricedProblem]
    snapshot: NotRequired[PricedSnapshot]  # not on an online dish read as written
    typed: NotRequired[PricedTyped]
    uses: NotRequired[dict[str, int]]  # what one of it takes off the numbers left, where that is more than itself
    online: NotRequired[PricedOnline]
    old_pos: NotRequired[PricedOldPos]


class PricedBare(TypedDict):
    """A dish in the log with a price and nothing of the menu's. No hub writes one today: the menu prices
    every dish a screen rings and an online dish comes whole. A log may hold one all the same, and the
    hub's own tests put their dishes on a check this way."""

    name: str
    unit_price: Number
    tax_class: NotRequired[str]


# --- a dish as it was asked for ---------------------------------------------------------------------------


class RequestSelection(TypedDict):
    """A choice made in one of the dish's groups. One that is a dish of its own (a combination's entree)
    carries that dish's choices under it."""

    group_id: str
    option_id: str
    qty: NotRequired[int]
    prefix: NotRequired[str | None]  # no | extra | side | light
    notes: NotRequired[str | None]
    children: NotRequired[list[RequestSelection]]
    components: NotRequired[list[RequestComponent]]


class RequestComponent(TypedDict):
    component_id: str
    selections: NotRequired[list[RequestSelection]]
    components: NotRequired[list[RequestComponent]]
    notes: NotRequired[str | None]


class DishRequest(TypedDict):
    """The choices as the screen sent them and the menu read them (`pos.menu.service.request_from`), passed
    back so the screen can open them again. A screen's word: the hub stores it as it came once the menu
    could price it, which takes a `variant_id` and, of each choice, its group and its option."""

    variant_id: str
    entry_id: NotRequired[str | None]
    qty: NotRequired[int]
    selections: NotRequired[list[RequestSelection]]
    components: NotRequired[list[RequestComponent]]
    notes: NotRequired[str | None]
    price: NotRequired[str | int | float | None]  # typed when rung, for a dish that asks its price
    name: NotRequired[str | None]  # typed when rung, for an off-menu dish


# --- a dish on the order ----------------------------------------------------------------------------------


class LineVoided(TypedDict):
    """Of a dish voided after the kitchen had it: why, who, and the manager who approved."""

    reason: str | None
    reason_name: str
    by: str
    by_id: str | None
    approved_by: Approver | None
    at_ms: int


class LineMovedTo(TypedDict):
    """Of a dish that went to another check: where it is now, and who moved it."""

    order_id: str
    line_id: str
    by: str
    by_id: str | None
    device: str
    at_ms: int


class LineMovedFrom(TypedDict):
    """Of a dish that came from another check: where it was."""

    order_id: str
    line_id: str
    table: NotRequired[str]
    tab: NotRequired[str]


class LineCook(TypedDict):
    code: str
    name: str
    made: bool


class LineKitchen(TypedDict):
    """The kitchen's word on a dish (`pos.printing.made`): the stations that cook it and whether each has
    made its part, when all had, and when it went out."""

    cooks: list[LineCook]
    ready_ms: NotRequired[int]
    out_ms: NotRequired[int]


class ListedLine(TypedDict):
    """A dish as a list of orders carries it: everything but what it was configured as and priced at."""

    item: str
    qty: int
    seat: int | None  # on a to-go order: the bag it goes in
    course: str | None
    note: str
    rank: float  # its place on the check
    status: Literal["active", "removed", "void"]
    void_reason: str | None
    voided: LineVoided | None
    modified_after_fire: bool
    fired: bool
    on_hold: bool
    sent_ms: int | None
    replaces: str | None  # the line this one took the place of
    more_of: str | None  # the line of a sent dish this one is more of (pos.orders.more)
    by: str
    by_id: str | None
    went_with: str | None  # the dish whose suggestion it was rung from, by item code
    checks: list[int] | None  # the checks of a split table it was put on by hand
    moved_to: LineMovedTo | None
    moved_from: LineMovedFrom | None
    allergy: list[str]  # the allergens noted for its seat or the table that the dish contains
    done: dict[str, int]  # the stations that marked it made: when (wall-clock ms)


class OrderLine(ListedLine):
    """A dish on the order, whatever became of it: one taken off or voided stays, with its `status`."""

    request: DishRequest | None  # null on a dish that came with none: an online dish read as written
    priced: Priced | PricedBare | None
    kitchen: NotRequired[LineKitchen]  # only from `GET /orders/{order_id}`, on a dish the kitchen spoke of


# --- the rest of the order --------------------------------------------------------------------------------


class OrderAllergy(TypedDict):
    seat: int | None  # null: the whole table's
    allergens: list[str]
    note: str
    by: str
    by_id: str | None


class CarriedFrom(TypedDict):
    order_id: str
    discount_id: str


OrderDiscount = TypedDict(
    "OrderDiscount",
    {
        "reason": str,
        "kind": str,  # percent | amount | comp
        "value": str,
        "line_id": str | None,
        "note": str,
        "applied_by": str,
        "approved_by": Approver | None,
        "active": bool,  # false: taken off again, and kept for the audit
        "from": NotRequired[CarriedFrom],  # only on one that came along with its dish from another check
        "points": NotRequired[int],
        "reward": NotRequired[str],
    },
)
"""A discount as the log holds it, under its id. What it takes off is on the check, not here."""


class OrderCharge(TypedDict):
    code: str
    name: str
    kind: str  # percent | amount
    value: str
    tax_class: str
    gratuity: bool
    applied_by: str
    approved_by: Approver | None
    active: bool  # false under a rule's code: that rule's automatic charge was taken off


class OrderPayment(TypedDict):
    method: str  # cash | card | elsewhere
    amount: str
    tendered: str | None
    note: str
    by: str
    check: NotRequired[int]


class ListedOrder(TypedDict):
    """An order in `GET /orders?brief=1`."""

    order_id: str
    status: Literal["open", "closed", "void"]
    fields: OrderFields
    lines: dict[str, ListedLine]  # by line id, in check order
    allergies: list[OrderAllergy]
    fired: dict[str, str]  # a course ("*": everything): the stamp of the fire that sent it
    discounts: dict[str, OrderDiscount]
    charges: dict[str, OrderCharge]
    payments: dict[str, OrderPayment]
    opened_ms: int | None
    due: NotRequired[Money]  # on a to-go order that took money: what is still to pay
    seated: NotRequired[list[str]]  # the parties the host seated on it, by name


class Order(TypedDict):
    """An order as its log replays it."""

    order_id: str
    status: Literal["open", "closed", "void"]
    fields: OrderFields
    lines: dict[str, OrderLine]  # by line id, in check order
    allergies: list[OrderAllergy]
    fired: dict[str, str]  # a course ("*": everything): the stamp of the fire that sent it
    discounts: dict[str, OrderDiscount]
    charges: dict[str, OrderCharge]
    payments: dict[str, OrderPayment]


class Orders(TypedDict):
    """`GET /orders`: the orders, newest activity first, and where the log stands."""

    orders: list[Order] | list[ListedOrder]  # `brief`: the second
    # `recent`: how many open checks nobody touched for days, which are not among them (`pos.orders.left_open`)
    left_open: NotRequired[int]
    cursor: int


class LastOrder(TypedDict):
    """`GET /orders/last`: the order a phone number opened last today."""

    phone: str
    day: str
    order: Order | None


__all__ = ["LastOrder", "Order", "Orders"]
