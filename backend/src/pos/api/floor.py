"""The floor on the wire: the map with its open checks, tonight's turn for a table, and the plan a manager draws.
The rules live in `pos.floor`; these are the calls.

- `GET /floor`: the plan with the open checks on each table, the timers, the tables booked today, the turn
  and who is seated: what the floor map polls.
- `POST /floor/turn` `{staff_id, server_id, on}`: a host's word on who is in tonight's turn.
- `GET /settings/floor_plan`: the plan as it stands, for the floor editor, with the tables in use.
- `PUT /settings/floor_plan` (manager token): saves the plan the editor drew. 409 `table_busy`,
  `table_booked` for taking a table in use off the floor.
- `DELETE /settings/floor_plan` (manager token): back to the plan the hub came with.
"""

from __future__ import annotations

from decimal import Decimal
from typing import TYPE_CHECKING, Annotated, Any, Protocol

from fastapi import Depends, FastAPI, HTTPException, Response
from pydantic import BaseModel, Field

from .. import localtime
from ..floor import Drawing, clean_floor_plan, in_turn, last_sat, plan_of, punched, said, say, table_status
from ..identity.powers import holds
from ..identity.staff import Directory, roster
from ..identity.tokens import Grant
from ..orders.check import check_for
from ..printing.made import ready_of
from ..settings import SettingStore
from ..sync.oplog import OpStore
from ..sync.pgstore import ReadOnlyError
from ..timeclock import TimeClock
from .answers import gives
from .answers.floor import Floor, FloorPlanKept, TurnSaid
from .auth import Signing, a_manager, acting, powers_of, somebody
from .conditional import polled
from .old_logs import field
from .seated import Tagging, seated_by_check

if TYPE_CHECKING:
    from threading import Lock

    from ..floor.plan import FloorPlan
    from ..orders.adjustments import PricingRules
    from ..printing.service import PrintService
    from ..reservations import Reservations
    from ..tax.model import TaxProfile
    from .feed import ChangeFeed

if TYPE_CHECKING:
    from ..sync.pgstore import PgOpStore


class TurnIn(BaseModel):
    """A host's word on tonight's turn for a table: `server_id` is in it (`on`) or out of it, says `staff_id`."""

    staff_id: str = Field(max_length=120)
    server_id: str = Field(max_length=120)
    on: bool


class FloorRoomIn(BaseModel):
    id: str | None = Field(None, description="left out for a new room, which gets one from its name")
    name: str


class FloorTableIn(BaseModel):
    id: str = Field(description="the name orders carry for the table; a new id is a new table")
    label: str = Field("", description="what the map writes on the table; its id when left out")
    room: str = Field(description='the room\'s id, or "#0" for the first of `rooms` while that has none yet')
    x: float = Field(description="where its middle is, in the plan's own units")
    y: float
    w: float
    h: float
    seats: int = 2
    shape: str = "rect"
    rotation: float = 0
    kind: str = "table"


class FloorPlanIn(BaseModel):
    """The floor as the floor editor drew it: the rooms in the order the map lists them, and every table."""

    rooms: list[FloorRoomIn] = Field(max_length=50)
    tables: list[FloorTableIn] = Field(max_length=500)


class Needs(Signing, Tagging, Drawing, Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    clock: TimeClock
    feed: ChangeFeed
    floor: FloorPlan
    pricing: PricingRules
    printing: PrintService
    reservations: Reservations
    settings: SettingStore
    store: OpStore | PgOpStore
    taxes: TaxProfile
    turning: Lock


def add_floor(app: FastAPI) -> None:
    """`GET /floor`, `POST /floor/turn`, and `GET`, `PUT` and `DELETE /settings/floor_plan`."""
    hub: Needs = app.state

    @app.get("/floor", responses=gives(Floor))
    def read_floor() -> Response:
        """The floor plan with the open checks on each table, for the floor map. Each check says what its table
        is waiting on and since when (`timer`: a stage and `since_ms`, from the order log), and `timers` holds
        the location's warning times for each stage, so the map can draw a ring that drains as the time runs.
        Each check names its server (`server`, `server_id`): whoever opened the table, or whoever it was given to.
        A check with dishes the kitchen marked made that have not gone out says how many (`ready`) and when the
        last of them was made (`ready_ms`), for the mark that tells a server the food is up; how long the map
        shows it is the map's to say.
        `holds` are the tables booked for today: under each table's id, the reservations still standing that
        hold it, the earliest first, each with its `name`, `size` and `time` and the moments the map counts
        against (`pos.reservations.Booking.as_hold`); a table nobody booked is not in it.
        `turn` is tonight's turn for a table (`pos.floor.turn`): the staff ids of the people in it, whose
        turn it is first; nobody until a host says who is on, or the time clock does.
        `seated` is who sits at the tables: under the id of each open check the host seated a party on, from
        its reservation or the waitlist, its parties, the first to sit first, each by its `name` with the
        `tags` its number carries (`pos.api.seated.seated_by_check`); a walk-in's check is not in it. The
        number and the note are not told, and nothing of it is on the check.
        Nothing here moves with the clock: an answer stays the same until an order, a setting, the
        reservation book, the waitlist, a guest's tags or who is on the time clock changes (and when a new
        day of service begins)."""
        store: OpStore | PgOpStore = hub.store
        entries = store.index(status="open")
        # What has no table is on none of the map's, and its sum is not worked out for it: a to-go order, a bar
        # tab. (Every order the website sent and nobody closed was: 2,000 of them, at every change.)
        at_tables = [state for state in store.views(entries) if state.fields.get("table") not in (None, "")]
        totals = {s.order_id: Decimal(check_for(s, hub.taxes, hub.pricing)["total"]) for s in at_tables}
        plan = plan_of(hub)
        coursing = hub.settings.get("coursing")
        return polled(
            {
                **plan.as_json(),
                "courses": coursing["courses"] if coursing["enabled"] else [],  # what a line can be coursed by now
                "timers": hub.settings.get("table_timers"),
                "status": table_status(
                    at_tables,
                    totals,
                    [c["id"] for c in coursing["courses"]],
                    ready=lambda state: ready_of(state, skips=hub.printing.skips),
                ),
                "moves": True,  # a table's check can move and merge here (pos.orders.moves)
                "holds": hub.reservations.holds(),
                "turn": turn_now(),
                "seated": seated_by_check(hub, (entry.order_id for entry in entries)),
                "cursor": store.cursor,
            }
        )

    def turn_now() -> list[str]:
        """Tonight's turn for a table as it stands: the people in it by staff id, whose turn it is first."""
        store: OpStore | PgOpStore = hub.store
        settings: SettingStore = hub.settings
        day = localtime.service_day_of(store.now_ms())
        since, until = localtime.service_day(day)
        words = said(settings.get("turn"), day)
        clock: TimeClock = hub.clock
        punches = punched(clock.store.began(since, until)) if settings.get("time_clock")["enabled"] else {}
        if not words and not punches:
            return []  # nobody was said to be on: the day's checks need no reading
        takers = [person for person in roster(hub.staff, powers_of(hub)) if person["takes_tables"]]
        return in_turn(takers, words, punches, last_sat(store.views(store.index(opened_since=since)), since))

    @app.post("/floor/turn", dependencies=[Depends(somebody)], responses=gives(TurnSaid))
    def say_turn(body: TurnIn) -> dict[str, Any]:
        """A host's word on tonight's turn for a table: `server_id` is in it (`on`) or out of it. Whoever gives
        tables out says it (`assign_tables`: 403 `not_allowed` from anybody else), of somebody who takes them
        (422 `no_tables` for putting in one who does not; anybody can be taken out). 404 `unknown_staff` for
        a server the hub does not know. Who says it is whoever signed in at the screen, by the token of their
        sign-in and not by `staff_id` (`pos.api.auth.acting`): 401 `signed_out` with nobody signed in. The
        word holds until the night is over or another is said, and the time clock's later word counts over it
        (`pos.floor.turn`). Answers with the `turn` as it stands now."""
        directory: Directory = hub.staff
        host, server = acting(hub, body.staff_id), directory.get(body.server_id)
        if server is None:
            raise HTTPException(404, {"error": "unknown_staff", "message": "Nobody here has this id."})
        powers = powers_of(hub)
        if not holds(powers, host.role, "assign_tables"):
            raise HTTPException(
                403, {"error": "not_allowed", "message": "Whoever gives tables out says who is in the turn."}
            )
        if body.on and not holds(powers, server.role, "take_tables"):
            raise HTTPException(422, {"error": "no_tables", "message": f"{server.name} does not take tables."})
        store: OpStore | PgOpStore = hub.store
        settings: SettingStore = hub.settings
        # Everybody's words are one setting: it is read, this word is put in, and the whole of it is written
        # back. As one step, so that two hosts who each put somebody in at the same moment are both heard
        # (the second word was written over the first, and that server got no table).
        with hub.turning:
            now = store.now_ms()
            word = say(
                settings.get("turn"),
                localtime.service_day_of(now),
                server.staff_id,
                body.on,
                at_ms=now,
                by_id=host.staff_id,
                by=host.name,
            )
            try:
                settings.put("turn", word)
            except ReadOnlyError as err:
                raise HTTPException(503, {"error": "read_only"}) from err
        hub.feed.changed("floor")
        return {"turn": turn_now()}

    def floor_plan_now() -> dict[str, Any]:
        """The plan as it stands, for the floor editor: with whether it is one a manager drew (`edited`,
        with `by` and `saved_ms`) and the tables that cannot be taken off it just now: the ones with an open
        check (`busy`) and the ones a reservation still to come holds (`booked`)."""
        store: OpStore | PgOpStore = hub.store
        saved = hub.settings.get("floor_plan")
        return {
            **plan_of(hub).as_json(),
            "edited": bool(saved["plan"]),
            "by": saved["by"] if saved["plan"] else "",
            "saved_ms": saved["saved_ms"] if saved["plan"] else 0,
            # a table as the order's own answer says it: a log from before the door may hold anything
            # there, and what is no table is on no plan, so it would stop every plan from being saved
            # (docs/operations.md, "A log from before the door")
            "busy": sorted(
                {
                    str(table)
                    for state in store.views(store.index(status="open"))
                    if (table := field(state, "table")) not in (None, "")
                }
            ),
            "booked": sorted(hub.reservations.holds()),
        }

    def keep_floor_plan(plan: dict[str, Any] | None, by: str) -> dict[str, Any]:
        """Stores the plan (None for the one the hub came with) unless that would take a table off the floor
        that is in use: 409 `table_busy` for one with an open check, `table_booked` for one a reservation
        still to come holds. Every floor map follows at once."""
        now = floor_plan_now()
        ids = {table["id"] for table in plan["tables"]} if plan else {table.id for table in hub.floor.tables}
        for error, held, why in (
            ("table_busy", now["busy"], "has an open check: close it or move it to another table first"),
            ("table_booked", now["booked"], "is held by a reservation: give that another table first"),
        ):
            gone = [table for table in held if table not in ids]
            if gone:
                raise HTTPException(409, {"error": error, "tables": gone, "message": f"Table {gone[0]} {why}."})
        store: OpStore | PgOpStore = hub.store
        try:
            hub.settings.put(
                "floor_plan", {"plan": plan, "by": by if plan else "", "saved_ms": store.now_ms() if plan else 0}
            )
        except ReadOnlyError as err:
            raise HTTPException(503, {"error": "read_only"}) from err
        hub.feed.changed("floor")
        return floor_plan_now()

    @app.get("/settings/floor_plan", responses=gives(FloorPlanKept))
    def read_floor_plan() -> dict[str, Any]:
        """The floor plan as it stands, for the floor editor: `width`, `height`, `rooms` and `tables` as
        `GET /floor` gives them, `edited` (a manager drew it; false for the plan the hub came with), and the
        ids of the tables that cannot be taken off the plan just now (`busy`, `booked`)."""
        return floor_plan_now()

    @app.put("/settings/floor_plan", responses=gives(FloorPlanKept))
    def write_floor_plan(body: FloorPlanIn, grant: Annotated[Grant, Depends(a_manager)]) -> dict[str, Any]:
        """A manager saves the floor as the floor editor drew it (`pos.floor.clean_floor_plan`: 422
        `bad_value` with the reason for a plan that cannot be). A table's id is the name orders carry for
        it: one that keeps its id keeps its open check, its reservations and its history wherever it is
        moved and however it is sized. The app's editor sends a renamed table under its new name as its
        id, which makes it a new table and the old one gone. A table in use cannot go (409 `table_busy`,
        `table_booked`), so it cannot be renamed that way either. Every floor map redraws at once."""
        try:
            plan = clean_floor_plan(body.model_dump())
        except ValueError as err:
            raise HTTPException(422, {"error": "bad_value", "message": str(err)}) from err
        return keep_floor_plan(plan, grant.name)

    @app.delete("/settings/floor_plan", dependencies=[Depends(a_manager)], responses=gives(FloorPlanKept))
    def reset_floor_plan() -> dict[str, Any]:
        """A manager puts the floor back to the plan the hub came with. Refused like a save while a table
        that plan does not have is in use."""
        return keep_floor_plan(None, "")
