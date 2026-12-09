"""Who is at the screen, on the wire: the sign-in, a PIN on the spot, the staff by name, and what a person sets
for themselves. The rules are `pos.identity`; a session is checked in `pos.api.auth`.

- `POST /signin` `{device, pin | tag_uid}`: who a PIN or a badge belongs to, with the token of their session.
  401 `unknown_credential` (`demo_pin` for a PIN from the guide on a hub that is no demo), 423 `locked`.
- `POST /approvals` `{device, pin, purpose, order_id}`: a PIN on the spot for one thing on one order (a
  discount or charge, the void of a sent dish, a tax exemption); the answer is a short-lived token the screen
  puts on the operation. 403 `not_allowed` for a role that does not hold that power.
- `GET /staff`: the staff by name and role, with who takes tables and who gives them out.
- `GET` and `PUT /staff/{staff_id}/preferences`: text size, contrast and language; a person sets their own.

Signing in by face is `pos.api.faces`; the list of the staff a manager keeps is `pos.api.staff`.
"""

from __future__ import annotations

import logging
from typing import TYPE_CHECKING, Any, Protocol

from fastapi import Depends, FastAPI, HTTPException, Request, Response
from pydantic import BaseModel, Field

from ..identity.powers import holds
from ..identity.preferences import PreferenceStore
from ..identity.staff import Directory, Locked, roster
from ..identity.tags import sign_in_by_tag
from ..orders.adjustments import APPROVAL_TTL
from ..sync.pgstore import ReadOnlyError
from .answers import gives
from .answers.staff import Approval, PreferencesOf, Roster, SignedIn
from .auth import Allowing, Signing, acting, address_of, powers_of, sign_in_token, somebody
from .conditional import polled

if TYPE_CHECKING:
    from ..devices import DevicesSeen
    from ..identity.staff_list import StaffList
    from ..identity.tags import TagStore

log = logging.getLogger(__name__)


DEMO_PIN = (
    "That PIN is from the guide, and this hub does not take those. Ask a manager for a PIN of your own. "
    "If no manager can sign in: at the hub, run sudo hubctl staff pin <a manager's name>."
)
"""What the sign-in pad is told when a PIN from the guide is typed on a hub that is no demo, while somebody
is still left with only that (docs/staff.md, "The demo PINs")."""


class SignInIn(BaseModel):
    device: str
    pin: str | None = None
    tag_uid: str | None = None
    photo_id: str | None = None


class PreferencesIn(BaseModel):
    """What a staff member sets for themselves; a key left out keeps its stored value."""

    text_scale: float | None = Field(None, description="1.0 is the normal size; 0.8 to 1.6")
    high_contrast: bool | None = None
    locale: str | None = None
    my_tables: bool | None = Field(None, description="the floor map picks out this person's own tables")


class ApprovalIn(BaseModel):
    """A PIN on the spot, for one purpose on one order: a discount or a charge (`adjust`), the void of a dish
    the kitchen already has (`void`), or marking the check tax exempt (`exempt`). A manager's, an owner's,
    or that of anyone whose role the location handed that power to."""

    device: str
    pin: str
    purpose: str = Field("adjust", pattern="^(adjust|void|exempt)$")
    order_id: str


class Needs(Signing, Allowing, Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    devices: DevicesSeen
    preferences: PreferenceStore
    staff_list: StaffList
    tags: TagStore


def add_identity(app: FastAPI) -> None:
    """`POST /signin`, `POST /approvals`, `GET /staff` and a person's preferences."""
    hub: Needs = app.state

    @app.post("/approvals", responses=gives(Approval))
    def approve(body: ApprovalIn, request: Request) -> dict[str, Any]:
        """A PIN on the spot for one thing on one order: a discount or a charge (`adjust`), the void of a sent
        dish (`void`), marking the check tax exempt (`exempt`). A manager's or an owner's always, and that of
        anyone whose role the location handed that power to (`GET /settings/powers`); 403 `not_allowed` for
        anyone else. The answer is a short-lived token the terminal puts on the operation as `approval`; the
        hub records who it was, never the token."""
        directory: Directory = hub.staff
        try:
            found = directory.by_pin(body.pin, device=body.device, address=address_of(request))
        except Locked as err:
            raise HTTPException(423, {"error": "locked", "seconds": round(err.seconds_left)}) from err
        if found is None:
            raise HTTPException(401, {"error": "unknown_credential"})
        if not holds(powers_of(hub), found.role, body.purpose):
            raise HTTPException(403, {"error": "not_allowed", "role": found.role, "power": body.purpose})
        token, grant = hub.tokens.issue(
            found.staff_id, found.name, found.role, APPROVAL_TTL, scope=f"{body.purpose}:{body.order_id}"
        )
        return {
            "approval": token,
            "staff_id": grant.staff_id,
            "name": grant.name,
            "role": grant.role,
            "expires": grant.expires,
        }

    @app.post("/signin", responses=gives(SignedIn))
    def sign_in(body: SignInIn, request: Request) -> dict[str, Any]:
        """Who this PIN or tag belongs to. The app shows the name; it never sees the staff list."""
        hub.devices.heard(body.device)
        directory: Directory = hub.staff
        try:
            if body.pin is not None:
                found = directory.by_pin(body.pin, device=body.device, address=address_of(request))
            elif body.tag_uid is not None:
                found = sign_in_by_tag(
                    hub.tags, directory, body.tag_uid, device=body.device, address=address_of(request)
                )
            else:
                raise HTTPException(422, {"error": "no_credential"})
        except Locked as err:
            raise HTTPException(423, {"error": "locked", "seconds": round(err.seconds_left)}) from err
        if found is None:
            try:
                guides = body.pin is not None and hub.staff_list.guide_pin(body.pin)
            except Exception as err:  # noqa: BLE001 - a list that cannot be read just now: a wrong PIN, no error
                log.warning("staff: could not look whether a PIN is the guide's (%s)", type(err).__name__)
                guides = False
            if guides:
                raise HTTPException(401, {"error": "demo_pin", "message": DEMO_PIN})
            raise HTTPException(401, {"error": "unknown_credential"})
        return {
            "staff_id": found.staff_id,
            "name": found.name,
            "role": found.role,
            "method": found.method,
            "preferences": hub.preferences.get(found.staff_id),
            **sign_in_token(hub.tokens, found),
        }

    @app.get("/staff", responses=gives(Roster))
    def read_staff() -> Response:
        """The staff by name and role: who a table can be given to (`takes_tables`: to start the servers,
        bartenders and managers) and who may seat a party for someone else or hand a table over
        (`assigns_tables`: to start the hosts and managers). The location's table of powers says who it is
        now (`GET /settings/powers`, `take_tables` and `assign_tables`). A server is given a table by opening
        it; a host picks the server as the party is sat."""
        return polled({"staff": roster(hub.staff, powers_of(hub))})

    @app.get("/staff/{staff_id}/preferences", responses=gives(PreferencesOf))
    def read_preferences(staff_id: str) -> dict[str, Any]:
        """Text size, contrast and language as this staff member set them, with defaults filled in."""
        preferences: PreferenceStore = hub.preferences
        return {"staff_id": staff_id, "preferences": preferences.get(staff_id)}

    @app.put("/staff/{staff_id}/preferences", dependencies=[Depends(somebody)], responses=gives(PreferencesOf))
    def write_preferences(staff_id: str, body: PreferencesIn) -> dict[str, Any]:
        """Sets the keys given and keeps the rest, so they follow the person to the next device. A person
        sets their own: 403 `not_yours` for anybody else's."""
        if acting(hub, staff_id).staff_id != staff_id:
            raise HTTPException(403, {"error": "not_yours", "message": "A person sets these for themselves."})
        preferences: PreferenceStore = hub.preferences
        try:
            saved = preferences.put(staff_id, body.model_dump(exclude_none=True))
        except ValueError as err:
            raise HTTPException(422, {"error": "bad_preference", "message": str(err)}) from err
        except ReadOnlyError as err:
            raise HTTPException(503, {"error": "read_only"}) from err
        return {"staff_id": staff_id, "preferences": saved}
