"""What an operation carries, written down (docs/operations.md).

An order is the replay of its operations (ADR 3), and an operation is kept for good: in the log for as long
as the restaurant keeps its history, in a terminal's outbox for as long as no hub answers. What each kind
carries in its `data` was written in comments beside `pos.sync.oplog.KINDS`, and read by hand wherever the
log is replayed. Here each kind has a type, as each answer has one (`pos.api.answers`): a `TypedDict` for
its `data`, with the one or two keys the replay cannot do without marked `Required`.

Nothing is checked while the hub runs. `POST /orders/{id}/ops` refuses what its own rules refuse (an
unknown kind, a quantity out of range, a void without its reason) and does not read an operation against
its type; the replay passes over a key it does not know, as it must: an operation that waited a week in an
outbox is read by a hub that has changed since. (Where that falls short today, for an operation that lacks
what the replay needs: docs/operations.md, "What this does not do yet".) The declaration is held where that
costs nothing: every operation a test of the hub stores is read against the type of its kind, and may carry
no key the type does not name and no value of another kind (`tests/operations.py`, on for every test from
`tests/conftest.py`).

There are two shapes of an operation, and they differ in little. `DECLARED` is the operation as the log holds
it, after the hub has done its part on the way in: it prices the dish, numbers a to-go order, fills in the
name of a void's reason and the rule of a charge. `SENT` is the operation as a screen sends it, which is
the same but for three things a screen says in its own words and the hub writes down in the hub's: a
manager's `approval` (the token a PIN gave; the log holds who approved), the fee of a delivery (the band a
screen picked or the amount it typed; the log holds what that costs here) and a tax exemption (for whom
and under which certificate; the log holds who marked it and when as well). No stored operation carries a
screen's word for any of the three, and the tests hold that too. Nor does one carry what a screen's map
showed of a table when a tap opened its check (`free`), which the hub reads and does not write down at
all. And a screen may leave out the name of a dish it rings in (`item`), which the hub writes from its
menu: in the log it is always there.

Changing what a kind carries: a key an older reader can pass over is added here, and in the app where a
screen writes it. A key renamed, or one whose meaning changes, is a new version of the operation
(docs/op-versions.md)."""

from __future__ import annotations

from typing import Any, NotRequired, Required, TypedDict

from .answers import Approver, Number
from .answers.order import (
    CarriedFrom,
    DishRequest,
    FeeMeasured,
    LineMovedFrom,
    OrderFields,
    Priced,
    PricedBare,
)


class Said(TypedDict, total=False):
    """What an operation of any kind may carry beside its own."""

    offline: bool  # the screen stamped it while no hub answered (ADR 6); the replay passes over it
    by: str  # who did it, by name
    by_id: str | None  # and by staff id; null where the name is all there is


class Approved(TypedDict, total=False):
    """Of a kind a server may not do alone: who approved it, which the hub writes from the token a screen
    sent (`Asked`; `pos.orders.adjustments`, `pos.orders.voids`, `pos.orders.exempt`)."""

    approved_by: Approver | None


# --- the order as a whole -----------------------------------------------------------------------------------


class Create(Said, OrderFields):
    """The order begins: any of its fields (`pos.sync.oplog.ORDER_FIELDS`). The hub numbers a to-go order
    (`order_no`), writes `online` on one that came from the website, and writes the rule the order's check
    rounds to the cent by from then on (`cent_rule`, docs/rounding.md)."""


class SetField(Said, Approved, OrderFields):
    """Any of the order's fields, changed. A field set to null is cleared. One that marks the check exempt
    from sales tax comes with a manager's approval (`pos.orders.exempt`)."""


class Fire(Said, total=False):
    """Sends a course's dishes to the kitchen: the ones not sent yet and not on hold (docs/hold.md)."""

    course: str  # "*" is everything, and what a `fire` that names none means


class ClosingCharge(TypedDict):
    """An automatic charge as its rule stood when the check was closed."""

    code: str
    name: str
    kind: str  # percent | amount
    value: str
    tax_class: str
    gratuity: bool


class Close(Said, Approved, total=False):
    """The check is closed. The hub writes the automatic charges that applied then, so that a rule changed
    afterwards changes no closed check. Of a check closed with money owed it writes how much, why and which
    manager approved it (`pos.orders.unpaid`); of any other, none of the four."""

    charges: list[ClosingCharge]
    owed: str  # how much, in dollars and cents
    reason: str  # a reason from the location's list for this, by its code
    reason_name: str  # what that reason was called then


class ReopenedAfter(TypedDict, total=False):
    """What landed on a closed check, of a `reopen` the hub wrote by itself (`pos.orders.closed`): the step,
    the screen it came from and who did it, and what it put on the check, in the words of a check's history."""

    op_id: Required[str]
    what: Required[str]  # added | moved_in | changed | sent | charge | discount_removed
    device: str
    by: str
    by_id: str | None
    dish: str  # of a dish rung in or brought over, or made more of: its name, and how many it holds now
    qty: int


class Reopen(Said, Approved, total=False):
    """A closed check is opened again: by a manager, or by the hub itself when a dish landed on it, which
    then says what it came after (the hub's word: a screen's is dropped)."""

    after: ReopenedAfter


class VoidOrder(Said, Approved, total=False):
    """The whole order is void."""

    reason: str  # a reason from the location's list, by its code
    reason_name: str  # what that reason was called then: the hub fills it in


# --- its dishes ---------------------------------------------------------------------------------------------


class PricedKept(Priced):
    """A dish's snapshot as the log keeps it: what a screen is answered of it (`Priced`), and what the dish
    costs to make, which is in the log and in no answer to a screen (docs/cost-per-dish.md)."""

    cost: NotRequired[Number]
    option_costs: NotRequired[list[Number | None]]  # of each choice in `modifiers`, in their order


class _CameFrom(TypedDict("_CameFrom", {"from": NotRequired[LineMovedFrom]})):
    """`from`: the check a dish came from (`pos.orders.moves`). The hub adds that check's table or tab."""


class AddLine(Said, _CameFrom, total=False):
    """A dish is rung in. The same `line_id` twice is one dish."""

    line_id: Required[str]
    item: Required[str]  # the dish's code on the menu
    qty: int
    seat: int | None  # on a to-go order: the bag it goes in
    course: str | None
    note: str
    rank: float  # its place on the check
    request: DishRequest | None  # the choices as the screen sent them
    priced: PricedKept | PricedBare | None  # what the menu made of them then: the hub fills it in
    replaces: str  # the line this one takes the place of
    more_of: str  # the line of a sent dish this one is more of (pos.orders.more)
    went_with: str | None  # the dish whose suggestion it was rung from, by item code (docs/goes-with.md)
    checks: list[int] | None  # the checks of a split table it is on
    # Of a dish that came from another check (`from`), where the kitchen already had it:
    sent: str  # when it was sent, a stamp
    done: dict[str, int]  # the stations that had marked it made: when (wall-clock ms)
    moved_by: str  # who moved it, where that is not who rang it in
    moved_by_id: str | None


class MovedTo(TypedDict):
    order_id: str
    line_id: str


class MoveLine(Said, total=False):
    """A dish goes to another check, which takes it with an `add_line` that names where it came from. No
    void: the kitchen has cooked it or will, and it is still to be paid for, over there."""

    line_id: Required[str]
    to: Required[MovedTo]


class SetLine(Said, total=False):
    """A dish is changed (`pos.sync.oplog.LINE_FIELDS`): how many, the seat, the course, the note, its place
    on the check, the checks it is on, whether it is on hold."""

    line_id: Required[str]
    qty: int
    seat: int | None
    course: str | None
    note: str
    rank: float
    checks: list[int] | None
    on_hold: bool


class VoidLine(Said, Approved, total=False):
    """A dish comes off: removed if the kitchen has not seen it, void if it has. A void says why, and the
    hub fills in the reason's name, who approved, and whether the kitchen had it (`pos.orders.voids`)."""

    line_id: Required[str]
    reason: str  # a reason from the location's list, by its code
    reason_name: str
    sent: bool  # whether the kitchen had the dish: the hub's word, either way
    stood_in: bool  # it had not, and the dish had waited on hold: the hub's word


class Allergy(Said, total=False):
    """An allergy a guest told the server of, for one seat or (no seat) the whole table. One with neither
    allergens nor a note takes the allergy off."""

    seat: int | None
    allergens: list[str]  # by the menu's codes
    note: str


class Done(Said, total=False):
    """A station's screen says it has made dishes, or takes that back (`pos.printing.screen`)."""

    station: str
    line_ids: list[str]
    done: bool  # false takes it back


# --- money ------------------------------------------------------------------------------------------------


class _CarriedFrom(TypedDict("_CarriedFrom", {"from": NotRequired[CarriedFrom]})):
    """`from`: the discount on another check this one came along from, with its dish."""


class Discount(Said, Approved, _CarriedFrom, total=False):
    """Something comes off the check or one dish. One that spends a guest's points (reason `points`) says
    how many, and the hub fills in what they are worth, whose they are and what they do not count on
    (`pos.orders.spend`)."""

    discount_id: Required[str]
    reason: str
    kind: str  # percent | amount | comp
    value: str
    line_id: str | None
    note: str
    applied_by: str
    points: int
    worth: str
    guest: str  # the guest's phone number, digits only
    not_on: list[str]
    reward: str  # the dish the points are traded for


class RemoveDiscount(Said, total=False):
    discount_id: Required[str]


class Charge(Said, Approved, total=False):
    """A charge is added by hand: the screen names the rule (`code`), and the hub fills in the rule as it
    stands (`pos.orders.adjustments`)."""

    charge_id: Required[str]
    code: str
    name: str
    kind: str  # percent | amount
    value: str
    tax_class: str
    gratuity: bool
    applied_by: str


class RemoveCharge(Said, Approved, total=False):
    """A charge comes off. Under a rule's code as its id, it takes off the automatic charge of that rule."""

    charge_id: Required[str]
    code: str


class Pay(Said, total=False):
    """Money is taken."""

    payment_id: Required[str]
    method: str  # cash | card | elsewhere
    amount: str
    tendered: str | None  # what the guest handed over, of cash
    note: str
    check: int  # the one of a split table's checks it was for (`pos.orders.split`)


# --- as a screen sends it ---------------------------------------------------------------------------------


class Asked(TypedDict, total=False):
    """What a screen sends with a kind a server may not do alone: the token a manager's PIN gave it
    (`POST /approvals`). The hub stores who that was (`Approved`), and never the token."""

    approval: str


class FeePicked(TypedDict, total=False):
    """A screen's word for what a delivery costs: the band it picked from the location's list (`up_to`; null
    is no fee, on purpose) or an amount that was typed where the location allows one (`custom`), and what
    the map said of the way there. The hub writes the fee itself in its place (`DeliveryFee`:
    `pos.orders.delivery_fee`)."""

    up_to: str | None
    custom: str
    measured: FeeMeasured


class ExemptAsked(TypedDict):
    """A screen's word for a check that owes no sales tax: for whom, and under which certificate. The hub
    writes who marked it, when, and the manager whose PIN stood behind it (`OrderTaxExempt`:
    `pos.orders.exempt`)."""

    organisation: str
    certificate: str


class _FieldsSent(TypedDict, total=False):
    """The two fields of an order that a screen says in its own words."""

    delivery_fee: FeePicked | None
    tax_exempt: ExemptAsked | None


class CreateSent(Create, _FieldsSent):  # type: ignore[misc]
    """`create` as a screen sends it. `free` is what its map showed when the check was opened by a tap on a
    table: no check there. The hub, which knows, takes no second check for the table on that word and
    names the one it has (`pos.orders.free_table`); the log does not keep the word."""

    free: NotRequired[bool]


class SetFieldSent(SetField, Asked, _FieldsSent):  # type: ignore[misc]
    """`set_field` as a screen sends it: the approval is for marking the check exempt."""


class AddLineSent(AddLine):
    """`add_line` as a screen sends it: it may leave the dish's name to the hub, which writes it from the
    menu, or from the dish this one comes from or takes the place of."""

    # A checker lets no type ask for less than the one it is made from does, and that is what this one is
    # for. The door reads it as written here (`tests/contract/test_operations.py` holds what it requires).
    item: NotRequired[str]  # type: ignore[misc]


class CloseSent(Close, Asked):
    """`close` as a screen sends it. `nothing_due` is what it showed when Close was tapped: the hub, which
    knows, takes no close on that word while money is owed (`pos.orders.unpaid`); the log does not keep it.
    With money owed it carries a reason and a manager's approval instead."""

    nothing_due: NotRequired[bool]


class ReopenSent(Reopen, Asked):
    """`reopen` as a screen sends it."""


class VoidOrderSent(VoidOrder, Asked):
    """`void_order` as a screen sends it."""


class VoidLineSent(VoidLine, Asked):
    """`void_line` as a screen sends it."""


class DiscountSent(Discount, Asked):
    """`discount` as a screen sends it."""


class ChargeSent(Charge, Asked):
    """`charge` as a screen sends it."""


class RemoveChargeSent(RemoveCharge, Asked):
    """`remove_charge` as a screen sends it."""


DECLARED: dict[str, Any] = {
    "create": Create,
    "set_field": SetField,
    "add_line": AddLine,
    "move_line": MoveLine,
    "set_line": SetLine,
    "void_line": VoidLine,
    "fire": Fire,
    "close": Close,
    "reopen": Reopen,
    "void_order": VoidOrder,
    "discount": Discount,
    "remove_discount": RemoveDiscount,
    "charge": Charge,
    "remove_charge": RemoveCharge,
    "pay": Pay,
    "allergy": Allergy,
    "done": Done,
}
"""The type of each kind's `data`: every kind of `pos.sync.oplog.KINDS`, held to it by a test."""

SENT: dict[str, Any] = {
    **DECLARED,
    "create": CreateSent,
    "set_field": SetFieldSent,
    "add_line": AddLineSent,
    "void_line": VoidLineSent,
    "close": CloseSent,
    "reopen": ReopenSent,
    "void_order": VoidOrderSent,
    "discount": DiscountSent,
    "charge": ChargeSent,
    "remove_charge": RemoveChargeSent,
}
"""The type of each kind's `data` as a screen sends it: the same as `DECLARED` but where a screen says in its
own words what the hub then writes down in the hub's (`Asked`, `FeePicked`, `ExemptAsked`), and for a
dish's name, which a screen may leave to the hub. The app's tests are held to these
(`apps/pos_app/test/operations.json`), and the hub's door reads what it is sent against them
(`pos.api.door`)."""
