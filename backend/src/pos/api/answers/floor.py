"""`GET /floor`: the floor plan with the open checks on each table, for the floor map."""

from __future__ import annotations

from typing import NotRequired, TypedDict

from . import Money


class FloorRoom(TypedDict):
    id: str
    name: str
    x: float
    y: float
    w: float
    h: float


class FloorTable(TypedDict):
    id: str
    label: str
    room: str
    x: float
    y: float
    w: float
    h: float
    seats: int
    shape: str  # rect | round
    rotation: float
    kind: str  # table | booth | counter


class FloorCourse(TypedDict):
    id: str
    name: str


class TimerTimes(TypedDict):
    """Minutes until a table's ring turns to a warning, and until it is late (0: never)."""

    warn: int
    late: int


class TableTimers(TypedDict):
    """The location's warning times for each thing a table can be waiting on."""

    enabled: bool
    stages: dict[str, TimerTimes]  # sat | unsent | held | fired


class CheckTimer(TypedDict):
    stage: str  # sat | unsent | held | fired
    since_ms: int


class TableCheck(TypedDict):
    """An open check on a table, as the map shows it."""

    order_id: str
    guests: int | None
    guests_guessed: NotRequired[int]  # how many of them nobody counted (`pos.orders.party`), while there are any
    server: str | None
    server_id: str | None
    opened_ms: int | None
    items: int
    fired: list[str]  # the courses that went to the kitchen
    held: list[str]  # the courses with dishes that wait their turn
    total: Money | None
    timer: CheckTimer | None  # what the table is waiting on, and since when
    old_pos: NotRequired[bool]  # true on a check rung on the old DOS POS (docs/old-pos-orders.md), else absent
    ready: NotRequired[int]  # dishes the kitchen marked made that have not gone out
    ready_ms: NotRequired[int]  # when the last of them was made


class TableHold(TypedDict):
    """A reservation still standing that holds a table today, and the moments the map counts against."""

    id: str
    name: str
    size: int
    at_ms: int
    time: str
    arrived_ms: int | None
    held_ms: int
    soon_ms: int
    late_ms: int
    until_ms: int


class SeatedParty(TypedDict):
    """A party the host seated on a check, from its reservation or the waitlist."""

    name: str
    tags: list[str]


class Floor(TypedDict):
    width: float
    height: float
    rooms: list[FloorRoom]
    tables: list[FloorTable]
    courses: list[FloorCourse]  # what a dish can be coursed by now; none while coursing is off
    timers: TableTimers
    status: dict[str, list[TableCheck]]  # a table's id: its open checks
    moves: bool  # a table's check can move and merge on this hub
    holds: dict[str, list[TableHold]]  # a table's id: who booked it today, the earliest first
    turn: list[str]  # tonight's turn for a table, by staff id, whose turn it is first
    seated: dict[str, list[SeatedParty]]  # a check's id: who sits there
    cursor: int


class TurnSaid(TypedDict):
    """`POST /floor/turn`: tonight's turn as it now stands, by staff id, whose turn it is first."""

    turn: list[str]


class FloorPlanKept(TypedDict):
    """`GET`, `PUT` and `DELETE /settings/floor_plan`: the plan as it stands, for the floor editor."""

    width: float
    height: float
    rooms: list[FloorRoom]
    tables: list[FloorTable]
    edited: bool  # a manager drew it; false for the plan the hub came with
    by: str
    saved_ms: int
    busy: list[str]  # ids of the tables with an open check
    booked: list[str]  # and of the ones a reservation still to come holds


__all__ = ["Floor", "FloorPlanKept", "TurnSaid"]
