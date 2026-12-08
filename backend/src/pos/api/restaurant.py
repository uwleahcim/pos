"""The restaurant's own details on the wire: its name, address, phone and fax numbers, email address, website
and hours (`pos.restaurant`), which the papers print.

- `GET /settings/restaurant`: the details as the papers print them now.
- `PUT /settings/restaurant` (manager token): sets them.

`restaurant_of` is what every paper reads: the details a manager saved, or, until any were, the lines once
typed at the top of the bill. `greeting_of` is the same for a screen or a paper that shows the name alone.
"""

from __future__ import annotations

from collections.abc import Mapping
from typing import TYPE_CHECKING, Any, Protocol

from fastapi import Depends, FastAPI
from pydantic import BaseModel, Field

from ..restaurant import Restaurant, carried_over, restaurant_from
from ..settings import clean_restaurant
from .answers import gives
from .answers.settings import RestaurantKept
from .auth import a_manager
from .settings import write_setting

if TYPE_CHECKING:
    from ..settings import SettingStore


class RestaurantIn(BaseModel):
    """The restaurant's details as a manager sets them. One left out stays as it is; an empty one is taken
    off the papers."""

    name: str | None = Field(None, description="what the restaurant is called; it heads the bill, big")
    address: list[str] | None = Field(None, max_length=10, description="where it is, a line each, as on an envelope")
    phone: str | None = Field(None, description="its phone number, as it is to be printed")
    fax: str | None = Field(None, description="its fax number, as it is to be printed")
    email: str | None = Field(None, description="its email address")
    website: str | None = Field(None, description="its website")
    hours: list[str] | None = Field(
        None, max_length=20, description="when it is open, a line for each stretch of the week"
    )


class Needs(Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    location: str
    settings: SettingStore


def restaurant_of(app: FastAPI, bill: Mapping[str, Any] | None = None) -> Restaurant:
    """What the restaurant says of itself on its papers: the details a manager saved (Location settings,
    "Restaurant details"). Until they are saved once, what headed the bill before they had a page of their
    own stands in: the lines typed at the top of the bill (`bill`, the `bill` setting as it is or as it is
    being tried), the first as the name and the rest as the address; with no such lines, the hub's own name
    for the restaurant (`POS_LOCATION`)."""
    hub: Needs = app.state
    kept = hub.settings.get("restaurant")
    if kept.get("saved"):
        return restaurant_from(kept)
    header = (bill if bill is not None else hub.settings.get("bill")).get("header") or ()
    named = str(hub.location) if getattr(hub, "location_named", False) else ""
    return carried_over(header, named)


def greeting_of(app: FastAPI) -> tuple[str, ...]:
    """The restaurant's lines for what is headed with the first of them alone: the guest display greets with
    it and the day's report prints it. As on a bill, and none at all where the restaurant has no name: the
    first line of its address would pass for one."""
    place = restaurant_of(app)
    return place.head() if place.name else ()


def add_restaurant(app: FastAPI) -> None:
    """`GET` and `PUT /settings/restaurant`."""
    hub: Needs = app.state

    def details() -> dict[str, Any]:
        return {**restaurant_of(app).as_setting(), "saved": bool(hub.settings.get("restaurant").get("saved"))}

    @app.get("/settings/restaurant", responses=gives(RestaurantKept))
    def read_restaurant() -> dict[str, Any]:
        """The restaurant's details as its papers print them: `name`, `address` (its lines), `phone`, `fax`,
        `email`, `website` and `hours` (its lines), each empty where nothing was typed. `saved` is false
        until a manager has saved them once: the name and the address are then the lines that were typed
        at the top of the bill, carried over so that the bill prints as it did, and a page that shows them
        can say where they came from."""
        return details()

    @app.put("/settings/restaurant", dependencies=[Depends(a_manager)], responses=gives(RestaurantKept))
    def write_restaurant(body: RestaurantIn) -> dict[str, Any]:
        """A manager sets the restaurant's details; one left out of the call stays as it is (what was
        carried over from the top of the bill too). The next paper prints by them."""
        asked = {**restaurant_of(app).as_setting(), **body.model_dump(exclude_none=True)}
        write_setting(app, "restaurant", asked, clean_restaurant)
        return details()
