"""A customer per phone number: who is calling, what they ordered before, and one line to remember them by.

Nothing about a customer is typed in for its own sake. The orders already carry the number and the name
(`phone`, `customer_name`), and the log's index finds a number's orders however old they are (`index(phone=)`),
so a customer's name, how often they ordered, since when and what they had are read from the order log, the
same on every hub and in the cloud. The one thing kept here is the note ("no MSG", "side door"): a line a
person typed about the customer, by the number's digits.

`customer_card` is what a screen shows when the phone rings or a number is typed; `same_again` is a past
order's dishes as the menu sells them now, for a new order to start from. The card carries the tags a
manager put on the number in the guest list too (`pos.guest_tags`): they are kept there, not here, and only
read for the card. This is the first slice of the
customer records the architecture plans for later: no points, no messages to customers. An address is not
kept either: where a customer's latest delivery went is read off that order, like their name. So is how far
that address is: what the map said when the fee was picked is on the order, and `saved_trip` hands it to
the customer's next delivery, so the map service is asked once per customer and address.

The restaurant had customers before its first order here. Their list is loaded at the hub's terminal
(`pos.customers_before`, docs/customer-list.md), and the card of a number on it says what the list knows
until this POS knows better: the name, the e-mail address and the delivery address where no order here has
one, and under `before` how often and between which days they ordered before. A note that came with the list
is the customer's note like any other (`CustomerNotes.fill`).
"""

from __future__ import annotations

import os
import threading
from collections.abc import Callable, Mapping, Sequence
from datetime import date
from typing import Any, Protocol

from . import db, localtime
from .guest_details import ADDRESS, EMAIL, NAME, Typed, says, stands
from .guest_tags import GuestTags
from .maps import may_keep, same_address
from .orders.delivery_fee import fee_of
from .sync.oplog import OrderEntry, OrderState, is_delivery, phone_digits

NOTE_MAX = 120
"""How long the note about a customer may be: one line on a phone."""
RECENT = 5
"""How many past orders a card lists, newest first."""
SHORTEST = 7
"""A number with fewer digits is no customer: an extension, a blocked caller ID, a typo."""
_LOOK_AT = 40  # how many of the newest orders are opened to find RECENT with dishes on them


def clean_note(note: object) -> str:
    """The note on one line, no longer than `NOTE_MAX`."""
    return " ".join(str(note or "").split())[:NOTE_MAX].rstrip()


class CustomerNotes:
    """The notes people typed about customers, by the number's digits. In memory: tests and a laptop. Every
    hub and the cloud use `PgCustomerNotes`."""

    def __init__(self) -> None:
        self._notes: dict[str, dict[str, Any]] = {}
        self._lock = threading.Lock()

    def get(self, phone: str) -> dict[str, Any] | None:
        with self._lock:
            kept = self._notes.get(phone)
            return dict(kept) if kept else None

    def put(self, phone: str, note: str, *, by: str, at_ms: int) -> dict[str, Any]:
        """Keeps `note` for the number (an empty one too: the note was taken off) with who wrote it and when."""
        kept = {"note": note, "by": by, "at_ms": at_ms}
        with self._lock:
            self._notes[phone] = kept
        return dict(kept)

    def all(self) -> dict[str, str]:
        """Every note there is, by the number's digits: what a list of the customers shows beside each."""
        with self._lock:
            return {phone: kept["note"] for phone, kept in self._notes.items() if kept["note"]}

    def written(self) -> dict[str, tuple[str, str]]:
        """Every number somebody ever wrote a note for, a note that was taken off again too: the note and
        who wrote it."""
        with self._lock:
            return {phone: (kept["note"], kept["by"]) for phone, kept in self._notes.items()}

    def fill(self, notes: Mapping[str, str], *, by: str, at_ms: int, apply: bool = True) -> dict[str, int]:
        """The notes that come with a list of customers (`pos.customers_before`), each kept where the number
        has no note of its own: no note was ever written for it, or the one it has is this list's from an
        earlier load (`by` is the list's name) and nobody changed it since. A note a person wrote stays, and
        so does a note a person took off. A note that is still the list's own and that `notes` no longer
        has is taken off: the list is what was handed in, not what was handed in once. Says how many were
        `written`, how many were the `same` already, how many numbers `kept` their own and how many of the
        list's are `gone`; with `apply` false nothing is written and the counts are what it would take."""
        have = self.written()
        counts = {"written": 0, "same": 0, "kept": 0, "gone": 0}
        for phone, note in notes.items():
            was = have.get(phone)
            if was is not None and was[1] != by:
                counts["kept"] += 1
            elif was is not None and was[0] == note:
                counts["same"] += 1
            else:
                counts["written"] += 1
                if apply:
                    self.put(phone, note, by=by, at_ms=at_ms)
        for phone, (note, who) in have.items():
            if who == by and note and phone not in notes:
                counts["gone"] += 1
                if apply:
                    self.put(phone, "", by=by, at_ms=at_ms)
        return counts


class ReadOnlyError(RuntimeError):
    """This database is a standby: the note is saved on the primary."""


class PgCustomerNotes(CustomerNotes):
    """The same calls, in PostgreSQL, so a note is there after a restart and on the hub that takes over."""

    def __init__(self, dsn: str) -> None:
        super().__init__()

        self._pool = db.pool(dsn)

    def close(self) -> None:
        self._pool.close()

    def get(self, phone: str) -> dict[str, Any] | None:
        from psycopg import errors

        try:
            with self._pool.connection() as conn:
                row = conn.execute(
                    "SELECT note, updated_by, updated_ms FROM customer_note WHERE phone = %s", (phone,)
                ).fetchone()
        except errors.UndefinedTable:
            return None  # a standby whose primary has not been updated yet
        return None if row is None else {"note": row[0], "by": row[1], "at_ms": int(row[2])}

    def put(self, phone: str, note: str, *, by: str, at_ms: int) -> dict[str, Any]:
        from psycopg import errors

        try:
            with self._pool.connection() as conn:
                conn.execute(
                    """
                    INSERT INTO customer_note (phone, note, updated_by, updated_ms) VALUES (%s, %s, %s, %s)
                    ON CONFLICT (phone) DO UPDATE
                        SET note = EXCLUDED.note, updated_by = EXCLUDED.updated_by, updated_ms = EXCLUDED.updated_ms
                    """,
                    (phone, note, by, at_ms),
                )
        except errors.ReadOnlySqlTransaction as err:
            raise ReadOnlyError("this database is a standby") from err
        return {"note": note, "by": by, "at_ms": at_ms}

    def all(self) -> dict[str, str]:
        from psycopg import errors

        try:
            with self._pool.connection() as conn:
                rows = conn.execute("SELECT phone, note FROM customer_note WHERE note <> ''").fetchall()
        except errors.UndefinedTable:
            return {}  # a standby whose primary has not been updated yet
        return {str(phone): str(note) for phone, note in rows}

    def written(self) -> dict[str, tuple[str, str]]:
        from psycopg import errors

        try:
            with self._pool.connection() as conn:
                rows = conn.execute("SELECT phone, note, updated_by FROM customer_note").fetchall()
        except errors.UndefinedTable:
            return {}  # a standby whose primary has not been updated yet
        return {str(phone): (str(note), str(by)) for phone, note, by in rows}


def default_notes() -> CustomerNotes:
    """PostgreSQL when DATABASE_URL is set (every hub and the cloud), memory otherwise (tests, a laptop)."""
    dsn = os.environ.get("DATABASE_URL")
    return PgCustomerNotes(dsn) if dsn else CustomerNotes()


class _Store(Protocol):
    def index(self, *, phone: str | None = None) -> list[OrderEntry]: ...
    def views(self, entries: Sequence[OrderEntry]) -> list[OrderState]: ...


class _Before(Protocol):
    def get(self, phone: str) -> dict[str, Any] | None: ...


class _Details(Protocol):
    def of(self, phone: str) -> dict[str, Typed]: ...


def _noon_ms(day: object) -> int | None:
    """A day of the restaurant's calendar as a moment a screen can name the day of (`localtime.noon_ms`);
    None for what is no day."""
    return localtime.noon_ms(day) if isinstance(day, date) else None


def _dishes(state: OrderState) -> list[dict[str, Any]]:
    return [{"qty": line.qty, "item": line.item} for line in state.ordered_lines() if line.active]


def called(typed: Typed | None, named: tuple[str, int] | None, older: str = "", tab: str = "", tagged: str = "") -> str:
    """What a customer is called, the one place that says so. What a manager typed of their name in the guest
    list stands (`pos.guest_details.stands`: `typed`, None where nobody typed one), then the name on their
    newest order that has one (`named`, with when that order was opened), then the name the list of the
    customers from before has (`older`). For want of all of those it is what a bar tab with their number was
    called (`tab`), and last the name the number was tagged by, from its reservation or its party on the
    waitlist (`tagged`). A manager who emptied the name's box said that nothing known until then names
    them: neither a tab nor a tag does then."""
    name = stands(typed, named, older)
    return name if typed is not None else name or tab or tagged


_NAME_AT_ONCE = 4  # how many of a number's newest orders are opened at a time to find one with a name


def name_of(store: _Store, phone: object, *, older: str = "", tagged: str = "", details: _Details | None = None) -> str:
    """The name `customer_card` says of this number, and nothing else of it: what a line of the list of
    numbers says while one is typed (`pos.phone_list`). It opens the number's newest orders a few at a time
    and stops at the first that has a name, where the card opens them all for what else it says; a test
    holds the two together. `older` is the name the list of the customers from before has for the number
    and `tagged` the name it was tagged by, each empty for none: whoever asks about many numbers has read
    both lists once."""
    digits = phone_digits(phone)
    if len(digits) < SHORTEST:
        return ""
    typed = (details.of(digits) if details is not None else {}).get(NAME)
    if typed is not None and typed.said:
        return typed.said
    entries = [e for e in store.index(phone=digits) if e.status != "void" and e.first_ms is not None]
    entries.sort(key=lambda e: (e.first_ms, e.order_id), reverse=True)
    entries = entries[:_LOOK_AT]
    named: tuple[str, int] | None = None
    tab = ""
    for start in range(0, len(entries), _NAME_AT_ONCE):
        for state in store.views(entries[start : start + _NAME_AT_ONCE]):
            if state.is_tab:
                tab = tab or state.tab_name
            elif named is None:
                name = str(state.fields.get("customer_name") or "").strip()
                named = (name, state.first.wall_ms if state.first is not None else 0) if name else None
        if named is not None:
            break
    return called(typed, named, older, tab, tagged)


def customer_card(
    store: _Store,
    notes: CustomerNotes,
    phone: object,
    *,
    total: Callable[[OrderState], str],
    tags: GuestTags | None = None,
    before: _Before | None = None,
    details: _Details | None = None,
) -> dict[str, Any]:
    """What is known of the customer at this number: the name on their latest order that has one (a bar tab's name is
    what the bar calls the tab, and names them only where no other order of theirs has one; the name the
    number was tagged by, from its reservation or its party on the waitlist, only where nothing else names
    them: `called`), how many
    orders they placed (voided ones do not count), when the first and the latest were opened, the note, the
    `tags` a manager put on them in the guest list (read from the `tags` given; none without it), where
    their latest delivery went (`address`, with `address_note`, what was said for the driver that time; a
    catering order's note is about its event and is not handed back), the `email` on their latest order
    that has one, and
    their latest `RECENT` orders that have dishes on them, each with what it came to (`total` works that out)
    and its dishes. `known` is false for a number with no order, no note and no tag, and for one too short
    to be a customer's. Read from the log's index: only the orders listed are replayed, and the store keeps
    those.

    A number on the list of the customers from before (`before`, `pos.customers_before`; none without it)
    is known too. The list's name, e-mail address and delivery address stand where no order here has one:
    what was said on an order here is newer. `before` on the card is how often they ordered before this
    POS (`orders`) and when the first and the latest of those were (`first_ms`, `last_ms`: noon of that
    day, null where the list does not say); null for a number the list does not have. `orders`, `first_ms`
    and `last_ms` of the card itself stay what they were, the orders placed here.

    What a manager typed about the number in the guest list (`details`, `pos.guest_details`; nothing without
    it) is what the card says of it: the name, the e-mail address and the address typed there stand, whatever
    an order says, and one whose box was emptied there is said only by an order opened since
    (`pos.guest_details.stands`). A number somebody typed something about is `known`."""
    digits = phone_digits(phone)
    card: dict[str, Any] = {
        "phone": digits,
        "known": False,
        "name": "",
        "note": "",
        # the words a manager put on them in the guest list ("VIP"), for whoever takes the call or the order
        "tags": [],
        "orders": 0,
        "first_ms": None,
        "last_ms": None,
        "recent": [],
        # where their latest delivery went, and what was said for the driver then: what the form offers
        # the next time they want one brought
        "address": "",
        "address_note": "",
        # the email address on their latest order that has one: what the next order of theirs starts with
        "email": "",
        # what the restaurant knew of them before this POS, where its list has their number
        "before": None,
    }
    if len(digits) < SHORTEST:
        return card
    kept = notes.get(digits)
    if kept:
        card["note"] = kept["note"]
    carried = tags.get(digits) if tags is not None else None
    if carried:
        card["tags"] = list(carried["tags"])
    entries = [e for e in store.index(phone=digits) if e.status != "void" and e.first_ms is not None]
    entries.sort(key=lambda e: (e.first_ms, e.order_id), reverse=True)
    if entries:
        card.update(orders=len(entries), first_ms=entries[-1].first_ms, last_ms=entries[0].first_ms)
    recent: list[dict[str, Any]] = []
    tab = ""  # what a bar tab with their number was called: their name only for want of another
    # what the newest order that says it says of their name, their e-mail address and where a delivery goes,
    # each with when that order was opened: what was typed about them by hand is weighed against it
    named: tuple[str, int] | None = None
    mailed: tuple[str, int] | None = None
    sent: tuple[str, int] | None = None
    sent_note = ""
    for state in store.views(entries[:_LOOK_AT]):
        opened = state.first.wall_ms if state.first is not None else 0
        if state.is_tab:
            tab = tab or state.tab_name
        elif named is None:
            name = str(state.fields.get("customer_name") or "").strip()
            named = (name, opened) if name else None
        if mailed is None:
            email = "".join(str(state.fields.get("email") or "").split())
            mailed = (email, opened) if email else None
        if sent is None and is_delivery(state.fields):
            address = " ".join(str(state.fields.get("address") or "").split())
            sent = (address, opened) if address else None
            # a catering order's note is about its event ("set up by 11:30"), not about the door
            if address and state.fields.get("channel") != "catering":
                sent_note = " ".join(str(state.fields.get("event_note") or "").split())
        dishes = _dishes(state)
        if not dishes or len(recent) >= RECENT:
            continue
        # The order's number only where it is a whole number: a log from before the door may hold one that is
        # words or a list (docs/operations.md, "A log from before the door"), and the card then says none.
        order_no = state.fields.get("order_no")
        recent.append(
            {
                "order_id": state.order_id,
                "opened_ms": state.first.wall_ms if state.first is not None else None,
                "order_no": order_no if type(order_no) is int else None,
                "status": state.status,
                "channel": str(state.fields.get("channel") or ""),
                "total": total(state),
                "items": dishes,
            }
        )
    listed = before.get(digits) if before is not None else None
    old = listed or {}
    typed = details.of(digits) if details is not None else {}
    # (the name a number was tagged by is asked for only where it would be said)
    card["name"] = called(typed.get(NAME), named, str(old.get("name") or ""), tab) or (
        tags.names().get(digits, "") if carried and NAME not in typed and tags is not None else ""
    )
    card["email"] = stands(typed.get(EMAIL), mailed, str(old.get("email") or ""))
    card["address"] = stands(typed.get(ADDRESS), sent, str(old.get("address") or ""))
    # what was said for the driver goes with the address it was said of, and with no other
    if sent is not None and same_address(card["address"], sent[0]):
        card["address_note"] = sent_note
    if listed:
        card["before"] = {
            "orders": int(listed.get("orders") or 0),
            "first_ms": _noon_ms(listed.get("first_day")),
            "last_ms": _noon_ms(listed.get("last_day")),
        }
    card["recent"] = recent
    card["known"] = bool(entries) or bool(card["note"]) or bool(card["tags"]) or bool(listed) or says(typed)
    return card


def saved_trip(store: _Store, phone: object, address: str, mark: str) -> dict[str, Any] | None:
    """How far this customer's address is, as the map said it the last time a delivery of theirs went
    there: `{"miles", "minutes", "service", "from"}`, read off their newest delivery to that address that
    has the figures. None when there is none: another number, another address (the case and the spaces
    aside), figures measured from another address of the restaurant's (`mark` is today's,
    `pos.maps.origin_mark`), or an order that was voided. Like the card, it opens only the customer's own
    newest orders."""
    digits = phone_digits(phone)
    if len(digits) < SHORTEST or not address.strip():
        return None
    entries = [e for e in store.index(phone=digits) if e.status != "void" and e.first_ms is not None]
    entries.sort(key=lambda e: (e.first_ms, e.order_id), reverse=True)
    for state in store.views(entries[:_LOOK_AT]):
        if not is_delivery(state.fields) or not same_address(state.fields.get("address"), address):
            continue
        measured = (fee_of(state.fields) or {}).get("measured")
        if measured is not None and measured.get("from") == mark and may_keep(measured.get("service")):
            return dict(measured)
    return None


_GONE = frozenset({"unknown_variant", "unknown_entry", "variant_not_offered", "inactive", "entry_mismatch"})
_CHOICE_GONE = frozenset({"option_hidden", "group_not_attached", "unknown_group", "unknown_component", "locked"})


def _why(problems: Sequence[dict[str, Any]]) -> str:
    """Why the menu will not sell a past dish today, in the words an operator tells the customer. The
    menu's own problems name ids (`CALROLL:roll is sold_out`): fine for a log, not for a screen."""
    first = problems[0] if problems else {}
    code = str(first.get("code") or "")
    if code in ("sold_out", "none_left"):
        if first.get("option_id"):
            return "One of its choices is sold out today."
        hidden = str(first.get("message") or "").endswith("hidden")
        return "It is off the menu today." if hidden else "It is sold out today."
    if code in _GONE:
        return "It is no longer on the menu."
    if code in _CHOICE_GONE:
        return "One of its choices is no longer offered."
    if code in ("too_few", "too_many", "max_qty"):
        return "Its choices have changed since."
    return "The menu does not sell it this way now."


def same_again(
    state: OrderState, price: Callable[[dict[str, Any]], tuple[dict[str, Any] | None, list[dict[str, Any]]]]
) -> dict[str, Any]:
    """A past order's dishes for a new order to start from: each with its choices as they were (`request`),
    priced by the menu as it sells today (`price` hands back the priced line, or the problems that stop the
    sale). `was` is what one cost then, so a screen can say a price moved. A dish the menu no longer sells that
    way (taken off, a choice gone, sold out now), and one that was typed in and never came from the menu, is
    under `missing` with why, and is not added: the operator rings it in by hand or tells the customer."""
    lines: list[dict[str, Any]] = []
    missing: list[dict[str, Any]] = []
    for line in state.ordered_lines():
        if not line.active:
            continue
        if not isinstance(line.request, dict):
            missing.append({"item": line.item, "qty": line.qty, "why": "It was typed in, not picked from the menu."})
            continue
        priced, problems = price(line.request)
        if priced is None:
            missing.append({"item": line.item, "qty": line.qty, "why": _why(problems)})
            continue
        lines.append(
            {
                "item": priced["name"],
                "qty": line.qty,
                "note": line.note,
                "request": line.request,
                "unit_price": priced["unit_price"],
                "was": (line.priced or {}).get("unit_price"),
            }
        )
    return {"order_id": state.order_id, "lines": lines, "missing": missing}
