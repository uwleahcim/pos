"""The reservation book on the wire. The rules live in `pos.reservations`; these are the calls.

- `GET /reservations?day=2026-11-21`: a day's book (today's without `day`). `booked` are the reservations
  still standing, in the order of their times, each with `id`, `name`, `size`, `phone`, `note`, `at_ms`,
  `day`, `time` ("18:30" on the restaurant's clock), `table` and `table_label` (the table held, or empty),
  `by`, `arrived_ms` (the party is here and waits), `soon_ms` and `late_ms` (when its time is near, and
  when it is past with nobody seated), `clash` (another reservation holding the same table within
  `hold_minutes`, or null), and `tags`, the words a manager put on its phone number in the guest list
  (`pos.guest_tags`; none for no number). `earlier` are the ones that ended, the last first, with `status`
  (`seated`, `cancelled` or `no_show`), `seated_table`, `seated_label`, `order_id` and `ended_by`. `counts`
  adds the day up, and `ahead` lists every day from `today` on with a reservation standing (`parties`,
  `guests`). The answer does not say what time it is, so a book nobody changed reads as unchanged (304).
  With `bonus=true`, each standing reservation of today's book also says the bonus that is due its number
  (docs/points.md, "The bonus in the host's book"): `back_due`, what a check of today would earn the guest
  for coming back, and `first_due`, what it would earn a number that is new (points; 0 for none, never
  both). A count, for the host to say at the door; none for another day's book, whose rules and days away
  are not today's. A screen that does not ask is answered as before.
- `GET /reservations/caller?phone=781 555 1234`: the reservations still standing, today's and later ones,
  that were made with this number, the soonest first (`booked`, each as above), with `today` and the number
  as it was compared (`phone`: its digits). For the screen that picks up a call: somebody calling about a
  table they booked lands on it. Nothing for a number too short to be one.
- `POST /reservations` `{staff_id, name, size, day, time, phone, note, table, id}`: books a table. 422
  `past_day` for a day that is over, `too_far` past a year ahead. `id` is what the screen calls the
  reservation (`pos.api.once`): sent twice, it is booked once, and the second answer is the book with the
  reservation as it stands.
- `PUT /reservations/{id}` (the same body, without `id`): puts a standing reservation right.
- `POST /reservations/{id}/arrived` `{staff_id, on}`: the party is here and waits (or `on: false`).
- `POST /reservations/{id}/seat` `{staff_id, table, order_id}`: the party sat down at that table;
  `order_id` is the check opened for it.
- `POST /reservations/{id}/cancel` `{staff_id, why}`: it ended without a table (`cancelled` or `no_show`).
- `POST /reservations/{id}/back` `{staff_id}`: it stands in the book again.

Anyone signed in keeps the book. Who that is comes from the token of their sign-in, which the screen sends
with every call, and not from `staff_id` (`pos.api.auth.acting`): 401 `signed_out` with nobody signed in.
Every change answers with the book of the reservation's day as it stands now and the `booking` that changed,
and tells the screens on the change feed (`reservations`). Each change takes `bonus=true` too (in the
address, as the read does): the answer then says the bonus that is due each standing reservation of today,
so the screen that made the change goes on showing it.

The floor map reads the tables held today with the floor itself (`holds` of `GET /floor`), and reads it again
when the feed says `reservations`.

404 `unknown_booking`, `unknown_table`; 409 `not_booked` (it sat down or was taken out; put it back first),
`not_today` (seating, here and no-show are for today's reservations), `day_over`, `too_many`.
"""

from __future__ import annotations

from typing import TYPE_CHECKING, Any, Protocol

from fastapi import FastAPI, HTTPException
from pydantic import BaseModel, Field

from ..floor import Drawing, plan_of
from ..guest_tags import with_tags
from ..identity.staff import Staff
from ..reservations import Booking, ReadOnlyError, Refused, Reservations, day_of
from ..sync.oplog import phone_digits
from .answers import gives
from .answers.host import BookingChanged, CallerBookings, DayBook
from .auth import Signing, acting
from .once import named
from .seated import Bonuses, Noting, note_guest, with_dues

if TYPE_CHECKING:
    from ..guest_tags import GuestTags
    from .feed import ChangeFeed


class WhoIn(BaseModel):
    staff_id: str = Field(max_length=120)


class BookingIn(WhoIn):
    name: str = Field(max_length=200)
    size: int
    day: str = Field(max_length=40)
    time: str = Field(max_length=40)
    phone: str = Field("", max_length=200)
    note: str = Field("", max_length=400)
    table: str = Field("", max_length=80)


class NewBookingIn(BookingIn):
    id: str | None = named("the reservation")


class ArrivedIn(WhoIn):
    on: bool = True


class SeatIn(WhoIn):
    table: str = Field(max_length=80)
    order_id: str = Field("", max_length=80)


class CancelIn(WhoIn):
    why: str = Field("cancelled", max_length=40)


class Needs(Signing, Noting, Bonuses, Drawing, Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    feed: ChangeFeed
    guest_tags: GuestTags
    reservations: Reservations


def add_reservations(app: FastAPI) -> None:
    hub: Needs = app.state

    def book() -> Reservations:
        return hub.reservations

    def known(staff_id: str) -> Staff:
        return acting(hub, staff_id)  # whoever signed in at the screen

    def refused(err: Refused) -> HTTPException:
        status = (
            404
            if err.code.startswith("unknown_")
            else 409
            if err.code in ("too_many", "not_booked", "not_today", "day_over")
            else 422
        )
        return HTTPException(status, {"error": err.code, "message": err.message})

    def held(table_id: str) -> tuple[str, str]:
        """The table a reservation holds, as the floor plan has it; none when it holds none."""
        if not table_id:
            return "", ""
        plan = plan_of(hub)
        table = plan.table(table_id)
        if table is None:
            raise HTTPException(404, {"error": "unknown_table", "message": "The floor plan has no such table."})
        return table.id, table.label

    def tagged(told: dict[str, Any]) -> dict[str, Any]:
        """A day's book with, on each reservation, the tags its number carries in the guest list: the
        hosts see who is coming. The floor map's holds are told none (`GET /floor`)."""
        carried = hub.guest_tags.all()
        told["booked"] = with_tags(told["booked"], carried)
        told["earlier"] = with_tags(told["earlier"], carried)
        if "booking" in told:
            told["booking"] = with_tags([told["booking"]], carried)[0]
        return told

    def due(told: dict[str, Any]) -> dict[str, Any]:
        """Today's book with, on each reservation still standing, the bonus that is due its number
        (`with_dues`): the host can say it at the door. Another day's book is told none: what a check
        of today would earn says nothing of that day."""
        if told["day"] != told["today"]:
            return told
        told["booked"] = with_dues(hub, told["booked"])
        if told.get("booking", {}).get("status") == "booked":
            told["booking"] = with_dues(hub, [told["booking"]])[0]
        return told

    def done(change: Any, bonus: bool = False) -> dict[str, Any]:
        """Makes a change, tells the screens, and answers with the book of that day and the reservation
        changed; with `bonus`, as the read says it (`due`)."""
        try:
            booking: Booking = change()
        except Refused as err:
            raise refused(err) from err
        except ReadOnlyError as err:
            raise HTTPException(503, {"error": "read_only"}) from err
        note_guest(hub, "reservation", booking)  # seated with a number: a guest of that check, for the guest list
        hub.feed.changed("reservations")
        told = tagged(book().book(booking.day, changed=booking))
        return due(told) if bonus else told

    @app.get("/reservations", responses=gives(DayBook))
    def read_reservations(day: str | None = None, bonus: bool = False) -> dict[str, Any]:
        """A day's reservations (today's without `day`), and the days ahead that have any. With `bonus`,
        each standing reservation of today's book says the bonus that is due its number."""
        try:
            told = tagged(book().book(None if day is None else day_of(day)))
        except Refused as err:
            raise refused(err) from err
        return due(told) if bonus else told

    @app.get("/reservations/caller", responses=gives(CallerBookings))
    def caller_reservations(phone: str = "") -> dict[str, Any]:
        """The standing reservations made with a phone number, for whoever picks up its call."""
        booked = [booking.as_json() for booking in book().of_phone(phone[:200])]
        return {
            "phone": phone_digits(phone[:200]),
            "today": book().today().isoformat(),
            "booked": with_tags(booked, hub.guest_tags.all()) if booked else [],
        }

    @app.post("/reservations", responses=gives(BookingChanged))
    def add_booking(body: NewBookingIn, bonus: bool = False) -> dict[str, Any]:
        """A table is booked for a day and a time. Sent twice under the same `id`, it is booked once."""
        staff = known(body.staff_id)
        table, label = held(body.table)
        return done(
            lambda: book().add(
                body.name,
                body.size,
                body.day,
                body.time,
                phone=body.phone,
                note=body.note,
                table=table,
                table_label=label,
                by_id=staff.staff_id,
                by=staff.name,
                booking_id=body.id,
            ),
            bonus,
        )

    @app.put("/reservations/{booking_id}", responses=gives(BookingChanged))
    def change_booking(booking_id: str, body: BookingIn, bonus: bool = False) -> dict[str, Any]:
        """A standing reservation is put right."""
        known(body.staff_id)
        table, label = held(body.table)
        return done(
            lambda: book().change(
                booking_id,
                body.name,
                body.size,
                body.day,
                body.time,
                phone=body.phone,
                note=body.note,
                table=table,
                table_label=label,
            ),
            bonus,
        )

    @app.post("/reservations/{booking_id}/arrived", responses=gives(BookingChanged))
    def booking_arrived(booking_id: str, body: ArrivedIn, bonus: bool = False) -> dict[str, Any]:
        """The party is here and waits for its table, or is not after all."""
        known(body.staff_id)
        return done(lambda: book().arrive(booking_id, body.on), bonus)

    @app.post("/reservations/{booking_id}/seat", responses=gives(BookingChanged))
    def seat_booking(booking_id: str, body: SeatIn, bonus: bool = False) -> dict[str, Any]:
        """The party sat down at a table of the floor plan."""
        staff = known(body.staff_id)
        table, label = held(body.table)
        return done(
            lambda: book().seat(booking_id, table, table_label=label, order_id=body.order_id, by=staff.name), bonus
        )

    @app.post("/reservations/{booking_id}/cancel", responses=gives(BookingChanged))
    def cancel_booking(booking_id: str, body: CancelIn, bonus: bool = False) -> dict[str, Any]:
        """The reservation ended without a table: it was called off, or nobody came."""
        staff = known(body.staff_id)
        return done(lambda: book().cancel(booking_id, body.why, by=staff.name), bonus)

    @app.post("/reservations/{booking_id}/back", responses=gives(BookingChanged))
    def booking_back(booking_id: str, body: WhoIn, bonus: bool = False) -> dict[str, Any]:
        """A reservation that ended stands in the book again."""
        known(body.staff_id)
        return done(lambda: book().back(booking_id), bonus)
