"""Who the host seated on which check: what several modules of routes ask of the book, the waitlist and the
note of guests.

The host seats a party from its reservation or from the waitlist, and from then on that party sits on a
check. Six modules of routes need to know of it:

- the list of checks says whose each check is (`names_by_check`, `pos.api.orders`);
- the floor map says who sits at a table, and the tags their numbers carry (`seated_by_check`,
  `pos.api.floor`);
- the host's calls keep the note of guests in step with the book and the waitlist (`note_guest`,
  `pos.api.reservations` and `pos.api.waitlist`), and say the bonus that is due a party at the door
  (`with_dues`);
- a hub that starts notes every party that already sits (`note_seated`, `pos.api.guests`);
- when two checks are put together, the parties of the emptied one sit on the one that was kept
  (`follow_merges`, `kept_check`; `pos.api.owed`, which takes the operations).

None of these is a route. They stood in the module of the guest list's routes, and the other five imported
that module to get them (the audit of 2026-12-08, "Files that do several jobs").

Each takes the hub and names, beside it, what it reads of the hub (`Seating`, `Noting`, `Merging` and the
rest): a module that hands its hub to one of them builds its own `Needs` on that list
(tests/test_route_needs.py).
"""

from __future__ import annotations

import logging
from collections.abc import Iterable, Mapping
from typing import TYPE_CHECKING, Any, Protocol

from ..check_guests import ReadOnlyError as GuestsReadOnly
from ..check_guests import guest_of
from ..customers import SHORTEST
from ..guest_tags import tags_together
from ..sync.oplog import phone_digits

if TYPE_CHECKING:
    from collections.abc import Callable

    from ..check_guests import CheckGuests
    from ..guest_tags import GuestTags
    from ..reservations import Booking, Reservations
    from ..sync.oplog import OpStore
    from ..sync.pgstore import PgOpStore
    from ..waitlist import Party, Waitlist
    from .feed import ChangeFeed


MERGES_FOLLOWED = 20
"""How many merges in a row a party is followed through: far more than a night puts tables together."""

_log = logging.getLogger(__name__)


class Seating(Protocol):
    """What it takes of the hub (`app.state`) to say who the host seated on a check: the book and the
    waitlist. The helpers below each ask for a list like this one, and a module that hands its hub to one
    of them builds its own needs on that list (tests/test_route_needs.py)."""

    reservations: Reservations
    waitlist: Waitlist


class Noting(Protocol):
    """What it takes of the hub to note a guest of a check: the note of who sat on which
    (`pos.check_guests`)."""

    check_guests: CheckGuests


class NotingSeated(Seating, Noting, Protocol):
    """Both: what it takes to note every party the book and the waitlist seated (`note_seated`)."""


class Tagging(Seating, Protocol):
    """Who was seated, and the tags their numbers carry: what the floor map says of a table
    (`seated_by_check`)."""

    guest_tags: GuestTags


class Merging(NotingSeated, Protocol):
    """What it takes to move the parties of a merged check to the check that was kept (`follow_merges`):
    the log, which says where the emptied check went, the book, the waitlist and the note of guests to
    write it in, and the feed to tell the screens."""

    feed: ChangeFeed
    store: OpStore | PgOpStore


class Bonuses(Protocol):
    """What it takes of the hub to say the bonus that is due a number (`with_dues`): `dues_of`, which the
    guest list hangs there. `with_dues` reads it by name, so that a hub with none says no bonus of anybody
    (tests/orders/test_bonus_in_book.py); every hub `create_app` makes has one."""

    dues_of: Callable[..., Any]


def kept_check(store: Any, emptied: str) -> str | None:
    """The check that holds the dishes of `emptied` now, as the log says it: the one it was merged into
    (its `merged_into`), and the one that was merged into in its turn, to the end. None when `emptied` was
    merged into nothing, into a check this hub never heard of, or round in a ring."""
    seen = {emptied}
    at = emptied
    for _ in range(MERGES_FOLLOWED):
        view = store.view(at)
        if view is None:
            return None
        onto = view.fields.get("merged_into")
        if not isinstance(onto, str) or not onto:
            return at if at != emptied else None
        if onto in seen:
            return None
        seen.add(onto)
        at = onto
    return None


def follow_merges(state: Merging, ops: Iterable[Any]) -> list[str]:
    """Two tables were put together: one check took the other's dishes, and the emptied one was closed
    saying where they went (`set_field {merged_into}`, docs/moves.md). A party the host seated on the
    emptied check, from its reservation or the waitlist, sits on the check that was kept from now on, so
    that check, its table on the floor map and its row in the list of checks say whose it is. Called with
    the operations the log just took; it reads where the log says the emptied check went, so a merge
    told twice, or two merges that arrive the wrong way round, end at the same check.

    It writes which check the party sits on, in the book or on the waitlist, as seating it did: nothing
    on any check. The screens with the book or the waitlist open are told to read again (the feed's
    `reservations`, `waitlist`), and the topics told are handed back. Taking the operations must not fail
    because the book could not be written: that is logged, without a guest's name, and left."""
    told: list[str] = []
    for emptied in dict.fromkeys(op.order_id for op in ops if op.kind == "set_field" and op.data.get("merged_into")):
        try:
            kept = kept_check(state.store, emptied)
            if kept is None:
                continue
            _guests_follow(state, emptied, kept)
            for topic, book in (("reservations", state.reservations), ("waitlist", state.waitlist)):
                if book.follow(emptied, kept) and topic not in told:
                    told.append(topic)
        except Exception:  # noqa: BLE001 - the operations were taken: a book that cannot be written is left
            _log.exception("the parties of a merged check were not moved to the check that was kept")
    for topic in told:
        state.feed.changed(topic)
    return told


def _guests_follow(state: Merging, emptied: str, kept: str) -> None:
    """The guests noted on a merged check are guests of the check that was kept, for the guest list: the
    parties seated on it, and the customer whose number is typed on it. That number stays on the emptied
    check, which has no dish left and so is nobody's visit any more; here it is noted as a guest of the
    kept check, from when the emptied one was opened. Nothing is written on either check."""
    try:
        state.check_guests.follow(emptied, kept)
        view = state.store.view(emptied)
        phone = phone_digits(view.fields.get("phone")) if view is not None else ""
        if view is not None and len(phone) >= SHORTEST:
            at_ms = view.first.wall_ms if view.first is not None else state.store.now_ms()
            state.check_guests.put(guest_of("check", emptied, kept, phone, view.fields.get("customer_name"), at_ms))
    except GuestsReadOnly:
        pass  # a standby hub takes no operations of its own; the primary noted it
    except Exception:  # noqa: BLE001 - the operations were taken, and the parties are still to be moved
        _log.exception("the guests of a merged check were not noted on the check that was kept")


def with_dues(state: Bonuses, rows: Iterable[Mapping[str, Any]]) -> list[dict[str, Any]]:
    """Each row with the bonus that is due its number: `back_due`, what a check of today would earn the
    guest for coming back, and `first_due`, what it would earn a number that is new for a first visit
    (points; 0 for none, and never both). What a standing reservation of today or a party on the waitlist
    is answered with where the host's screen asks for it, so the host can say it at the door (docs/points.md,
    "The bonus in the host's book"). The number is the row's `phone`, compared by its digits; a row with
    none is due nothing, and a number on two rows is read once. A count and nothing else of the guest:
    how long they were away is not said. A read that fails is logged and says none: the book and the list
    are told whether or not a bonus can be read."""
    read = getattr(state, "dues_of", None)
    found: dict[str, tuple[int, int]] = {}

    def due(phone: object) -> tuple[int, int]:
        digits = phone_digits(phone)
        if read is None or len(digits) < SHORTEST:
            return 0, 0
        if digits not in found:
            try:
                found[digits] = read(digits)
            except Exception:  # noqa: BLE001 - who is coming is told whether or not the bonus can be read
                _log.exception("the bonus that is due a party could not be read")
                found[digits] = (0, 0)
        return found[digits]

    told: list[dict[str, Any]] = []
    for row in rows:
        back, first = due(row.get("phone"))
        told.append({**row, "back_due": back, "first_due": first})
    return told


def note_guest(state: Noting, source: str, row: Any) -> None:
    """A reservation (`source` "reservation") or a party of the waitlist ("waitlist") was changed: the note
    of who sat on which check (`pos.check_guests`) is brought in step with it. Seated on a check with a
    number left: a guest of that check, under the name and the number written there. Anything else (put
    back, no number, not seated): no guest of any. It is called after every change the host stand makes, so
    the note cannot fall behind the book. It must not stop that change: a failure is logged, without the
    guest's name, and left."""
    try:
        source_id = str(row.booking_id if source == "reservation" else row.party_id)
        phone = phone_digits(row.phone)
        if row.seated_ms is not None and row.order_id and len(phone) >= SHORTEST:
            state.check_guests.put(guest_of(source, source_id, row.order_id, phone, row.name, row.seated_ms))
        else:
            state.check_guests.drop(source, source_id)
    except GuestsReadOnly:
        pass  # a standby hub: the primary noted it, and this database is its copy
    except Exception:  # noqa: BLE001 - the host's change was made: the note of it is left
        _log.exception("a guest of a check was not noted")


def note_seated(state: NotingSeated) -> None:
    """Every party that sits on a check is noted as its guest: what a hub does when it starts, so the tables
    seated before it was updated count in the guest list too. Today's and yesterday's parties, as the book
    and the waitlist hand them out."""
    for source, book in (("reservation", state.reservations), ("waitlist", state.waitlist)):
        try:
            for row in book.seated():
                note_guest(state, source, row)
        except Exception:  # noqa: BLE001 - a book that cannot be read now is read at the next seating
            _log.exception("the seated parties were not noted as guests of their checks")


def seated_by_check(state: Tagging, order_ids: Iterable[str]) -> dict[str, list[dict[str, Any]]]:
    """Who sits at the tables, for the floor map (`GET /floor`, `seated`): under the id of each of these
    checks that the host seated somebody on, its parties, the first to sit first, each with the `name` on
    its reservation or its line of the waitlist and the `tags` its number carries. A check nobody was seated
    on (a walk-in's) is not in it. The name and the tags and no more: not the number, not the note. It reads
    the book, the waitlist and the tags, and no order."""
    seated = _seated_on(state, order_ids)
    carried = state.guest_tags.all() if any(row.phone for row in seated) else {}
    by_check: dict[str, list[dict[str, Any]]] = {}
    for row in seated:
        by_check.setdefault(row.order_id, []).append({"name": row.name, "tags": tags_together([row.phone], carried)})
    return by_check


def names_by_check(state: Seating, order_ids: Iterable[str]) -> dict[str, list[str]]:
    """Whose check it is, for the list of checks (`GET /orders?brief=true`, `seated` on a check): under the
    id of each of these checks that the host seated somebody on, the names of its parties, the first to sit
    first, each name once. A check nobody was seated on (a walk-in's, a to-go order) is not in it, and
    neither is one whose parties gave no name. The names and no more: not the number, not the note, not a
    tag. Today's and yesterday's parties are looked at, as for the floor map, so a check closed earlier in
    the day still says whose it was. It reads the book and the waitlist, and no order."""
    by_check: dict[str, list[str]] = {}
    for row in _seated_on(state, order_ids):
        name = " ".join(str(row.name or "").split())
        if name and name not in by_check.get(row.order_id, ()):
            by_check.setdefault(row.order_id, []).append(name)
    return by_check


def _seated_on(state: Seating, order_ids: Iterable[str]) -> list[Any]:
    """The reservations and the waitlist parties the host sat down on these checks, the first to sit first."""
    wanted = set(order_ids)
    if not wanted:
        return []
    parties: list[Booking | Party] = [*state.reservations.seated(), *state.waitlist.seated()]
    rows = [row for row in parties if row.order_id in wanted]
    return sorted(rows, key=lambda row: row.seated_ms or 0)
