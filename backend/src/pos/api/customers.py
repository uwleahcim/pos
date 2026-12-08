"""A customer on the wire, by phone number: who is calling, and the one line kept about them.

- `GET /customers/lookup?phone=`: the customer at a number, for the screen that takes their call: name,
  orders, the note, the tags, the points and the bonus a check of today would earn them, and what the
  restaurant knew of them before this POS (`pos.customers_before`). The whole card to a screen somebody
  signed in on; to one nobody did, the name and the tags alone (docs/security.md, "Who may read what").
- `GET /customers/tags?phone=`: only the tags a manager put on the number, while its call still rings.
- `PUT /customers/{phone}` `{note, by}`: keeps the one line about them (`pos.customers`). 503 `read_only` on
  a standby hub.
- `POST /customers/match` `{typed}` (somebody signed in): the numbers the hub knows that the digits typed in
  a phone box could become, each with the name its guest is known by (`pos.phone_list`). The digits go in
  the body, never in the address of the request, which a log could show.

The guest list, where a manager sees every guest and tags them, is `pos.api.guests`.
"""

from __future__ import annotations

import logging
from typing import TYPE_CHECKING, Any, Protocol

from fastapi import Depends, FastAPI, HTTPException, Query
from pydantic import BaseModel, Field

from ..customers import NOTE_MAX, SHORTEST, clean_note, customer_card, name_of
from ..customers import ReadOnlyError as NotesReadOnly
from ..orders.callers import phone_digits
from ..orders.check import check_for
from ..phone_list import LIST_MOST, TYPED_FROM, PhoneBook, digits_typed, matching
from ..sync.oplog import OpStore
from .answers import gives
from .answers.customers import CustomerCard, CustomerNote, CustomerTags, NumbersMatched
from .auth import Signing, acting_name, signed_in, signed_out, somebody

if TYPE_CHECKING:
    from collections.abc import Callable

    from ..customers import CustomerNotes
    from ..customers_before import CustomersBefore
    from ..guest_details import GuestDetails
    from ..guest_tags import GuestTags
    from ..orders.adjustments import PricingRules
    from ..tax.model import TaxProfile

if TYPE_CHECKING:
    from ..sync.pgstore import PgOpStore

log = logging.getLogger(__name__)


class CustomerNoteIn(BaseModel):
    """The line a person keeps about a customer ("no MSG", "side door"); empty takes it off."""

    note: str = Field(max_length=400)
    by: str | None = Field(None, max_length=80, description="who wrote it, by name")


class TypedNumberIn(BaseModel):
    """What stands in a phone box so far, as it was typed: digits, with whatever was typed between them."""

    typed: str = Field(max_length=40)


class _NoOrders:
    """The orders of a number no order carries: none. What its line is called is then read with no order
    looked for (`pos.customers.name_of`)."""

    @staticmethod
    def index(*, phone: str | None = None) -> list[Any]:
        return []

    @staticmethod
    def views(entries: Any) -> list[Any]:
        return []


GREETING = ("phone", "known", "name", "tags")
"""What `GET /customers/lookup` says of a number to a screen nobody is signed in on: what the banner of a
ringing call shows (`GET /customers/tags`), and the name."""


class Needs(Signing, Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    back_due_of: Callable[..., Any]
    customers: CustomerNotes
    customers_before: CustomersBefore
    first_due_of: Callable[..., Any]
    guest_details: GuestDetails
    guest_tags: GuestTags
    phone_book: PhoneBook
    points_of: Callable[..., Any]
    pricing: PricingRules
    store: OpStore | PgOpStore
    taxes: TaxProfile


def add_customers(app: FastAPI, book: PhoneBook | None = None) -> None:
    """`GET /customers/lookup`, `GET /customers/tags`, `PUT /customers/{phone}` and `POST /customers/match`.
    `book` is the hub's memory of the numbers it knows (`pos.phone_list`); a test hands in its own."""
    hub: Needs = app.state
    hub.phone_book = book if book is not None else PhoneBook()

    @app.get("/customers/lookup", responses=gives(CustomerCard))
    def read_customer(phone: str = Query(min_length=1, max_length=40)) -> dict[str, Any]:
        """The customer at this number, for the screen that takes their call: `name` (from their latest
        order), `orders` (how many, voided ones apart), `first_ms` and `last_ms`, the `note` kept about
        them, the `tags` a manager put on them in the guest list, and `recent`, their latest orders with
        dishes, each with its `total` and `items`. Numbers match by their digits. `known` is false for a
        number that never ordered and has no note and no tag. `points` is how many points they have
        (`pos.orders.points`), or null where the owner never set a rate. `back_due` is the bonus for coming
        back a check of today would earn them (0 for none) and `back_away` the days they were on no check
        before today (null for none): what whoever takes the order can tell them (`pos.api.guests`).
        `first_due` is the bonus for a first visit a check of today would earn a number that is new (0 for
        none); a number is never due both. `before` is what the restaurant knew of them before this POS,
        where its list has the number (docs/customer-list.md): `orders`, `first_ms`, `last_ms`; null for a
        number the list does not have. The `name`, the `email` and the `address` are what a manager typed
        of them in the guest list where they typed one (`pos.guest_details`), whatever an order says.

        All of it to a screen somebody signed in on (the sign-in's token, `pos.api.auth.signed_in`). To a
        screen nobody did, `phone`, `known`, `name` and `tags` alone: enough to greet the caller by name,
        and nothing of their note, their orders, their points or their address, which anybody on the
        network could otherwise read off a number (docs/security.md, "Who may read what"). A token that is
        forged or has run out is 401 `signed_out`, as on every call made in a person's name."""
        person = signed_in(hub)
        store: OpStore | PgOpStore = hub.store
        card = customer_card(
            store,
            hub.customers,
            phone,
            total=lambda state: check_for(state, hub.taxes, hub.pricing)["total"],
            tags=hub.guest_tags,
            before=hub.customers_before,
            # what a manager typed of their name, e-mail address and address stands (`pos.guest_details`)
            details=hub.guest_details,
        )
        if person is None:
            return {name: card[name] for name in GREETING}
        # how many points they have, where the owner set a rate (docs/points.md); null where none was ever set
        try:
            card["points"] = hub.points_of(card["phone"])
        except Exception:  # noqa: BLE001 - the card is told whether or not the points can be read
            log.exception("a customer's points could not be read")
            card["points"] = None
        # the bonus that is due them for coming back, where the owner set one (docs/points.md)
        try:
            due = hub.back_due_of(card["phone"])
        except Exception:  # noqa: BLE001 - the card is told whether or not the bonus can be read
            log.exception("a customer's bonus for coming back could not be read")
            due = None
        card["back_due"], card["back_away"] = due if due is not None else (0, None)
        # or, for a number that is new, the bonus for a first visit; a guest who is back is not new
        try:
            first = hub.first_due_of(card["phone"]) if due is None else None
        except Exception:  # noqa: BLE001 - the card is told whether or not the bonus can be read
            log.exception("a customer's bonus for a first visit could not be read")
            first = None
        card["first_due"] = first or 0
        return card

    @app.get("/customers/tags", responses=gives(CustomerTags))
    def read_customer_tags(phone: str = Query(min_length=1, max_length=40)) -> dict[str, Any]:
        """The `tags` a manager put on this number in the guest list, and nothing else about it: what a
        screen shows while the number's call still rings, before anybody has picked it up. Numbers match
        by their digits (`phone`); none for a number nobody tagged. It opens no order and names nobody,
        so every screen that rings can ask it."""
        digits = phone_digits(phone)
        carried = hub.guest_tags.get(digits) if digits else None
        return {"phone": digits, "tags": list(carried["tags"]) if carried else []}

    @app.post("/customers/match", responses=gives(NumbersMatched))
    def match_numbers(body: TypedNumberIn) -> dict[str, Any]:
        """The numbers the hub knows that the digits typed in a phone box could become
        (docs/customers.md, "A list of numbers while typing"): `matches`, each `{phone, name}` with the
        number as its digits and the name its guest is known by (the one `GET /customers/lookup` says of
        that number; empty for a guest nobody named), at most `most` of them. First the number itself
        where the hub knows it, then the numbers that begin the way the typing does, then the ones that do
        after their area code; among those of a kind, whoever the restaurant heard of last. `typed` is the
        digits the list is for, and `from` how many digits it takes before there is one: fewer are
        answered with no match.

        The numbers are the guest list's: every number an order here carries, the customers from before
        this POS, the guests a manager typed in, and the numbers that carry a tag. So this names the
        restaurant's guests by a few digits, and is answered only to a screen somebody signed in on: 401
        `signed_out` otherwise. A list is a help: where the numbers cannot be read just now there is none,
        and no error."""
        if signed_in(hub) is None:
            raise signed_out()
        digits = digits_typed(body.typed)
        answer: dict[str, Any] = {"typed": digits, "from": TYPED_FROM, "most": LIST_MOST, "matches": []}
        store: OpStore | PgOpStore = hub.store
        details = hub.guest_details
        try:
            known = hub.phone_book.listed(store, hub.customers_before, details, hub.guest_tags)
            answer["matches"] = [
                {
                    "phone": one.phone,
                    # (orders are looked for only where the book says an order carries the number)
                    "name": name_of(
                        store if one.here else _NoOrders,
                        one.phone,
                        older=one.older,
                        tagged=one.tagged,
                        details=details,
                    ),
                }
                for one in matching(digits, known)
            ]
        except Exception:  # noqa: BLE001 - a form is never failed for want of a list
            log.exception("the list of numbers could not be read")
            answer["matches"] = []
        return answer

    @app.put("/customers/{phone}", dependencies=[Depends(somebody)], responses=gives(CustomerNote))
    def save_customer(phone: str, body: CustomerNoteIn) -> dict[str, Any]:
        """Keeps the one line about the customer at this number (an empty one takes it off). Anyone at a
        terminal may write it, as anyone may take the order; it records who did."""
        digits = phone_digits(phone)
        if len(digits) < SHORTEST:
            raise HTTPException(422, {"error": "bad_value", "message": "That is not a phone number."})
        note = clean_note(body.note)
        store: OpStore | PgOpStore = hub.store
        try:
            by = acting_name(hub, body.by) or ""  # whoever signed in at the screen
            kept = hub.customers.put(digits, note, by=by.strip(), at_ms=store.now_ms())
        except NotesReadOnly as err:
            # A standby hub: the terminal moves to the next address, as for an order.
            raise HTTPException(503, {"error": "read_only"}) from err
        return {"phone": digits, "note": kept["note"], "max": NOTE_MAX}
