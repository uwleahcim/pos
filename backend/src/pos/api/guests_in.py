"""What the guests' calls take (`pos.api.guests`, where each is read): who pays a check and who paid it, the
rules of the points as a manager sets them, points given or taken by hand, and what is kept about a guest.

The answers are in `pos.api.answers.guests`. These were in `pos.api.guests` itself until that file had no
room left (`tests/test_code_health.py`)."""

from __future__ import annotations

from typing import Annotated, Any

from pydantic import BaseModel, Field, StrictInt


class PayerIn(BaseModel):
    """Who pays a check, as whoever serves the table says it: `party` is the `key` the check's guests were
    told with (`GET /orders/{id}/seated`), `pays` false takes the word back."""

    staff_id: str = Field(max_length=120)
    party: str = Field(max_length=200)
    pays: bool = True


class PaidIn(BaseModel):
    """Who paid a check, as whoever reads the guest list says it afterwards: `guest` is the `key` the
    check's guests were read with (`GET /reports/guests/payers`), `pays` false takes the word back."""

    guest: str = Field(max_length=200)
    pays: bool = True


class PointsIn(BaseModel):
    """The rules of the points as a manager sets them (`pos.orders.points`): how many a dollar earns (0 is
    off), what earns, and how many days points last; and what they are worth when spent (`worth`, 0 is
    off), whether they take money off alcoholic drinks and whether spending asks for a manager's PIN; and
    the dishes a guest can trade points for (`rewards`, the whole list: each an `item`, the `variant` meant
    where the dish has several sizes, and what one costs in `points`); and what a number that is new
    earns beside its first check's points (`first_visit`, 0 is none); and what a number earns for coming
    back (`back`, 0 is none) after how many days on no check (`back_days`). One left out stays as it is."""

    per_dollar: str | float | None = Field(None, description="points a dollar, 0 to 100; 0 is off")
    dine_in: bool | None = None
    takeout: bool | None = None
    delivery: bool | None = None
    catering: bool | None = None
    alcohol: bool | None = None
    first_visit: StrictInt | None = Field(
        None, description="the points a first visit earns beside its check's, a whole number; 0 is none"
    )
    slow: list[Annotated[dict[str, Any], Field(max_length=50)]] | None = Field(
        None,
        max_length=500,
        description="the days and hours that earn at another rate, the whole list: each its `days` "
        "(Monday 0 to Sunday 6), `times` the points, `from` and `until` as HH:MM or neither for all day, and "
        "the `name` the bill says with its days where it carries one",
    )
    slow_names: bool | None = Field(
        None,
        description="whether `slow` says the names of its slow times: where true, one that says no `name` "
        "has none; left out, as by a screen from before those names, it keeps the one its days have",
    )
    dates: list[Annotated[dict[str, Any], Field(max_length=50)]] | None = Field(
        None,
        max_length=500,
        description="the single dates that earn at another rate, the whole list: each its `date` as "
        "YYYY-MM-DD, `times` the points, `from` and `until` as HH:MM or neither for all day, and the `name` "
        "the bill says beside its day where it carries one",
    )
    yearly: list[Annotated[dict[str, Any], Field(max_length=50)]] | None = Field(
        None,
        max_length=500,
        description="the dates that come back every year, the whole list: each its `month` (1 to 12) and "
        "`day`, `times` the points, `from` and `until` as HH:MM or neither for all day, and the `name` the "
        "bill says beside its day where it carries one",
    )
    names: bool | None = Field(
        None,
        description="whether `dates` and `yearly` say the names of their dates: where true, a date that "
        "says no `name` has none; left out, as by a screen from before names, it keeps the one its day has",
    )
    days: int | None = None
    worth: str | float | None = Field(None, description="the dollars 100 points take off, 0 to 100; 0 is off")
    spend_alcohol: bool | None = None
    spend_pin: bool | None = None
    on_bill: bool | None = Field(None, description="whether the guest's bill says their points")
    ask_number: bool | None = Field(None, description="whether the bill of a check with no guest asks for a number")
    rewards_on_bill: bool | None = Field(
        None, description="whether the guest's bill names the dishes to be had for their points"
    )
    rewards: list[Annotated[dict[str, Any], Field(max_length=50)]] | None = Field(
        None, max_length=500, description="the dishes to be had for points: item, variant?, points"
    )
    slow_on_bill: bool | None = Field(
        None, description="whether a bill that says what its check earns names the slow times"
    )
    back: StrictInt | None = Field(
        None, description="the points coming back earns beside the check's, a whole number; 0 is none"
    )
    back_days: StrictInt | None = Field(
        None, description="how many days on no check make a guest one who comes back, a whole number"
    )


class HandPointsIn(BaseModel):
    """Points a manager gives a guest (`points` more than nothing) or takes away (less), by hand, with why.
    `pin` is the manager's, typed for this one change at the terminal `device`. `id` is what the screen
    calls the change: sent twice, it is made once."""

    points: int
    reason: str = Field(max_length=400)
    pin: str = Field(max_length=20)
    device: str = Field(max_length=120)
    id: str | None = Field(None, max_length=80)


class DetailsIn(BaseModel):
    """What a manager types about a guest by hand: their name, their e-mail address and their address. One
    left out stays as it is; one sent is kept as it was typed, an empty one too (`pos.guest_details`)."""

    name: str | None = Field(None, max_length=400)
    email: str | None = Field(None, max_length=400)
    address: str | None = Field(None, max_length=400)


class GuestIn(BaseModel):
    """What the restaurant keeps about a guest, written from the guest list: the note and the tags. One left
    out stays as it is; an empty one is taken off. `name` is what the guest is called where they are tagged
    (their reservation, their party): kept only with the tags of a number that carries one. `details` is
    what a manager types about the guest themselves: the name they go by, their e-mail address and their
    address."""

    note: str | None = Field(None, max_length=400)
    tags: list[str] | None = Field(None, max_length=50)
    name: str | None = Field(None, max_length=200)
    details: DetailsIn | None = None
