"""The phones on the wire: the desk phones linked to screens, how the hub stands with the PBX, and the push
relay that wakes a phone in the app (docs/push-relay.md).

- `GET` and `PUT /settings/desk_phones`: which screen each desk phone is linked to (a manager sets it).
- `GET /phones/answered?device=&wait=&after=`: the outside calls just answered on the desk phones linked to a
  screen, held open until there is a new one.
- `GET /phones/status`, `GET /phones/extensions`: the hub's link to the PBX, and the PBX's extensions.
- `GET /phones/calls/{call_id}`: where a call stands, for a phone a push woke.
- `PUT /push/devices`, `DELETE /push/devices/{token}`: a screen registers its push token, or takes it back.
- `GET /push/status`, `POST /push/test`: the relay as it stands, and a push by hand.

The recordings of calls on an order are `pos.api.calls`.
"""

from __future__ import annotations

from typing import TYPE_CHECKING, Any, Protocol

from fastapi import Depends, FastAPI, HTTPException, Query
from fastapi.concurrency import run_in_threadpool
from pydantic import BaseModel, Field

from ..devices import DEVICE
from ..phones.deskphones import EXTENSION, AmiWatcher, AnsweredCalls, clean_desk_phones
from ..push.devices import PushDevices, clean_device
from ..push.relay import PushRelay
from ..settings import SettingStore
from ..sync.pgstore import ReadOnlyError
from .answers import gives
from .answers.phones import CallsAnswered, CallStanding, PbxExtensions, PbxLink
from .answers.push import PushRegistered, PushRemoved, PushStatus, PushTried
from .answers.settings import DeskPhonesKept
from .auth import a_manager
from .settings import write_setting

if TYPE_CHECKING:
    from ..devices import DevicesSeen


class DeskPhoneLinkIn(BaseModel):
    extension: str = Field(description="the desk phone's extension on the PBX")
    device: str = Field(description="the device name the app shows under Settings")


class PushDeviceIn(BaseModel):
    """A screen's push token: `voip` for the phone in the app (with the extension it registers as), `alert`
    for a desk-phone pick-up."""

    device: str
    platform: str
    kind: str
    token: str
    extension: str = ""


class PushTestIn(BaseModel):
    device: str
    kind: str = "alert"


class DeskPhonesIn(BaseModel):
    """Which screen each desk phone is linked to: a call taken on the phone opens the caller's order there."""

    links: list[DeskPhoneLinkIn] = Field(default_factory=list, max_length=200)


class Needs(Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    answered: AnsweredCalls
    devices: DevicesSeen
    push_devices: PushDevices
    relay: PushRelay
    settings: SettingStore
    watcher: Any


def add_phones(app: FastAPI) -> None:
    """The desk phones' setting, `/phones/*` and `/push/*`."""
    hub: Needs = app.state

    @app.get("/settings/desk_phones", responses=gives(DeskPhonesKept))
    def read_desk_phones() -> dict[str, Any]:
        """Which screen each desk phone is linked to: `links`, a list of `{extension, device}`."""
        settings: SettingStore = hub.settings
        return settings.get("desk_phones")

    @app.put("/settings/desk_phones", dependencies=[Depends(a_manager)], responses=gives(DeskPhonesKept))
    def write_desk_phones(body: DeskPhonesIn) -> dict[str, Any]:
        """A manager links desk phones to screens; each extension once. The next call answered on a linked
        phone opens the caller's order on that screen."""
        saved = write_setting(app, "desk_phones", body.model_dump(), clean_desk_phones)
        hub.answered.links_changed()  # every screen waiting for a call hears where it stands now
        return saved

    # Desk phones: what the screens collect, and how the hub stands with the PBX ---------------------------------
    @app.get("/phones/answered", responses=gives(CallsAnswered))
    async def read_answered(
        device: str = Query(min_length=1),
        wait: float = Query(0, ge=0, le=30, description="seconds to hold the request for a call newer than `after`"),
        after: int = Query(0, ge=0, description="the `cursor` of this screen's last answer"),
    ) -> dict[str, Any]:
        """The outside calls answered in the last two minutes on the desk phones linked to this device, oldest
        first, each once by `id` and with its `age_ms` on the hub's clock; `linked` says whether any phone is
        linked to the device at all. With `wait`, the request is held until a call newer than `after` (the
        `cursor` of the last answer) is there, or the links change, so a pick-up reaches the screen at once.
        The app opens the caller's last order of the day for a fresh one, as it does when it picks up a call
        itself."""
        hub.devices.heard(device)
        answered: AnsweredCalls = hub.answered
        calls = await answered.wait(device, after=after, timeout=wait) if wait > 0 else answered.for_device(device)
        # the links are a setting, read from the database: on a thread, never on the loop every stream runs on
        linked = await run_in_threadpool(answered.linked, device)
        return {"device": device, "linked": linked, "calls": calls, "cursor": answered.cursor}

    @app.get("/phones/status", responses=gives(PbxLink))
    def read_phone_status() -> dict[str, Any]:
        """The hub's link to the PBX: configured (`POS_AMI_HOST`), connected and since when, what it has seen;
        `links` counts the desk phones a manager linked."""
        answered: AnsweredCalls = hub.answered
        pbx: AmiWatcher | None = hub.watcher
        status = pbx.status() if pbx is not None else {"configured": False, "connected": False}
        links = hub.settings.get("desk_phones")["links"]
        return {**status, **answered.counts, "links": len(links)}

    @app.get("/phones/extensions", responses=gives(PbxExtensions))
    async def read_extensions() -> dict[str, Any]:
        """The PBX's extensions, lowest first, each with `online` (a phone is registered on it), for a manager
        linking desk phones to pick from; `connected` says whether the hub reaches the PBX right now (nothing
        is listed otherwise)."""
        pbx: AmiWatcher | None = hub.watcher
        if pbx is None:
            return {"extensions": [], "connected": False}
        return {"extensions": await pbx.extensions(), "connected": bool(pbx.status().get("connected"))}

    @app.get("/phones/calls/{call_id}", responses=gives(CallStanding))
    def read_call(call_id: str) -> dict[str, Any]:
        """Where a call stands, by the id a push carried (`call`): `ringing`, `answered` (and on which
        extensions), `ended` or `unknown`. A phone woken for a call asks this to take its ringing screen down
        when the call was answered elsewhere or the caller gave up before its own invite arrived."""
        pbx: AmiWatcher | None = hub.watcher
        if pbx is None:
            return {"call": call_id, "state": "unknown", "answered": [], "number": "", "name": "", "dialed": ""}
        return pbx.tracker.state(call_id)

    # Push relay: the screens register their tokens, the hub wakes them (docs/push-relay.md) ----------------------
    @app.put("/push/devices", responses=gives(PushRegistered))
    def register_push(body: PushDeviceIn) -> dict[str, Any]:
        """A screen registers a push token, on every start and whenever it changes: `kind` is `voip` for the
        phone in the app (with the `extension` it registers as, which the hub marks on the PBX so the dial
        waits for the phone) or `alert` for a desk-phone pick-up. `configured` says whether this hub has an
        Apple key to push with; `env` is where Apple took the token, once known."""
        try:
            device = clean_device(body.model_dump(), device_pattern=DEVICE, extension_pattern=EXTENSION)
        except ValueError as err:
            raise HTTPException(422, {"error": "bad_value", "message": str(err)}) from err
        registry: PushDevices = hub.push_devices
        try:
            saved = registry.put(device)
        except ReadOnlyError as err:
            raise HTTPException(503, {"error": "read_only"}) from err
        hub.devices.heard(device.device)
        relay: PushRelay = hub.relay
        relay.marks_changed()
        return {
            "ok": True,
            "configured": relay.configured,
            "kind": saved.kind,
            "extension": saved.extension,
            "env": saved.env,
        }

    @app.delete("/push/devices/{token}", responses=gives(PushRemoved))
    def unregister_push(token: str) -> dict[str, Any]:
        """The phone was turned off in the app, or signed out: no more pushes to this token."""
        registry: PushDevices = hub.push_devices
        try:
            removed = registry.remove(token.strip().lower())
        except ReadOnlyError as err:
            raise HTTPException(503, {"error": "read_only"}) from err
        hub.relay.marks_changed()
        return {"ok": True, "removed": removed}

    @app.get("/push/status", responses=gives(PushStatus))
    def read_push_status() -> dict[str, Any]:
        """The hub's push relay: whether an Apple key is on it, what went out, the tokens registered (shortened),
        the extensions marked on the PBX (and any trouble marking them), and when the PBX's hook last spoke."""
        relay: PushRelay = hub.relay
        registry: PushDevices = hub.push_devices
        return {**relay.status(), "list": registry.listed()}

    @app.post("/push/test", responses=gives(PushTried))
    async def test_push(body: PushTestIn) -> dict[str, Any]:
        """A push to a screen by hand: a notification (`alert`), or a test call (`voip`) the phone shows."""
        if body.kind not in ("alert", "voip"):
            raise HTTPException(422, {"error": "bad_value", "message": "kind must be alert or voip"})
        relay: PushRelay = hub.relay
        return await relay.test(body.device.strip(), body.kind)
