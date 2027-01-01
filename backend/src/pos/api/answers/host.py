"""The host's two lists: the reservation book (`pos.api.reservations`, docs/reservations.md) and the waitlist
(`pos.api.waitlist`, docs/waitlist.md). Neither reads an order: a party seated on a check names it
(`order_id`) and nothing of it. The bonus that is due a number is a count the guest list works out
(`pos.api.seated.with_dues`), there only where the screen asked for it (`?bonus=true`). What a party on the
waitlist was texted is read from the conversation under its number (`pos.api.party_texts`)."""

from __future__ import annotations

from typing import NotRequired, TypedDict

from .settings import NamedById
from .texts import ThreadLast


class BookingClash(TypedDict):
    """Another reservation that holds the same table within the hold."""

    id: str
    name: str
    at_ms: int


class CallerBooking(TypedDict):
    """A reservation as `pos.reservations.Booking` writes it, with the tags its number carries."""

    id: str
    name: str
    size: int
    phone: str
    note: str
    at_ms: int
    day: str  # "2026-11-21"
    time: str  # "18:30", on the restaurant's clock
    table: str  # the table held, or empty
    table_label: str
    made_ms: int
    by: str
    online: str  # the website's number for it; empty for one the staff wrote
    status: str  # booked | seated | cancelled | no_show
    soon_ms: int
    late_ms: int
    arrived_ms: int | None
    seated_ms: int | None
    seated_table: str
    seated_label: str
    order_id: str
    ended_ms: int | None
    ended_by: str
    tags: list[str]


class Booking(CallerBooking):
    """A reservation in a day's book."""

    clash: BookingClash | None
    back_due: NotRequired[int]  # points; on a standing reservation of today's book, asked with `bonus`
    first_due: NotRequired[int]


class BookCounts(TypedDict):
    booked: int
    guests: int
    seated: int
    cancelled: int
    no_show: int


class BookAhead(TypedDict):
    """A day from today on with a reservation standing."""

    day: str
    parties: int
    guests: int


class DayBook(TypedDict):
    """`GET /reservations`: a day's book."""

    day: str
    today: str
    booked: list[Booking]  # still standing, in the order of their times
    earlier: list[Booking]  # the ones that ended, the last first
    counts: BookCounts
    ahead: list[BookAhead]
    whys: list[NamedById]  # why a reservation ends without a table
    hold_minutes: int
    most_guests: int
    most_ahead_days: int
    name_max: int
    note_max: int


class BookingChanged(DayBook):
    """What every change to a reservation answers: the book of its day as it stands now, and the
    reservation itself."""

    booking: Booking


class CallerBookings(TypedDict):
    """`GET /reservations/caller`: the standing reservations made with a number."""

    phone: str  # the number as it was compared: its digits
    today: str
    booked: list[CallerBooking]


class PartyText(TypedDict):
    """What the conversation under a waiting party's number says of it since it came."""

    can: bool  # whoever asks may text with guests
    stopped: bool  # the guest answered STOP: no text goes to them
    state: str  # of the text that its table is ready: empty (not texted) | waiting | sent | delivered | read | failed
    at_ms: int | None
    said: str  # why it did not go
    wrote: ThreadLast | None  # the guest's newest text, unless it was read and the party was texted after it
    unread: int  # how many of the guest's texts nobody has opened


class Party(TypedDict):
    """A party on the waitlist, as `pos.waitlist.Party` writes it, with the tags its number carries."""

    id: str
    name: str
    size: int
    phone: str
    quoted_minutes: int | None  # null: no wait was told
    note: str
    at_ms: int
    by: str
    called_ms: int | None
    status: str  # waiting | seated | left
    due_ms: int | None
    amber_ms: int | None
    seated_ms: int | None
    table: str
    table_label: str
    order_id: str
    left_ms: int | None
    left_why: str
    ended_by: str
    waited_minutes: int | None
    tags: list[str]
    text: NotRequired[PartyText | None]  # on a party still waiting; null where no text can go to it
    back_due: NotRequired[int]  # points; on a party still waiting, asked with `bonus`
    first_due: NotRequired[int]


class WaitCounts(TypedDict):
    waiting: int
    guests: int
    seated: int
    left: int
    average_wait_minutes: int | None  # of the parties seated; null with none


class Tonight(TypedDict):
    """`GET /waitlist`: tonight's list."""

    waiting: list[Party]  # in the order they came
    earlier: list[Party]  # off the list, the last to go first
    counts: WaitCounts
    quotes: list[int]  # the waits to offer, in minutes
    whys: list[NamedById]
    most: int
    most_guests: int
    name_max: int
    note_max: int


class PartyChanged(Tonight):
    """What every change to a party answers: the list as it stands now, and the party itself."""

    party: Party


class TextHeld(TypedDict):
    """A text that has not gone yet, and can be taken back."""

    id: str
    words: str
    seconds: int  # for how long to offer it


class PartyTexted(PartyChanged):
    """`POST /waitlist/{id}/text`: what every change answers, and the text while it can be taken back."""

    held: TextHeld | None


# (`from` is a word of the language, so this one is written the other way)
WaitSuggested = TypedDict(
    "WaitSuggested",
    {
        "from": int,  # the band of sizes: `from` to `to` guests
        "to": int,
        "like": bool,  # the parties counted are the band's own
        "minutes": int,  # the wait to mark, one of `quotes`
        "about_minutes": int,
        "by": str,  # pace | longest
        "ahead": int,
        "each_minutes": int,
        "longest_minutes": int | None,
        "seated": int,
    },
)
"""The wait to tell a party of one band of sizes (`pos.waitlist.suggestions`)."""


class WaitSuggestions(TypedDict):
    """`GET /waitlist/suggest`."""

    suggest: list[WaitSuggested]
    quotes: list[int]


__all__ = [
    "BookingChanged",
    "CallerBookings",
    "DayBook",
    "PartyChanged",
    "PartyTexted",
    "Tonight",
    "WaitSuggestions",
]
