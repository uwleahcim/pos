"""The time clock: a person's punch, a manager's corrections and the hours of a stretch of time
(`pos.api.timeclock`, `pos.timeclock`, docs/time-clock.md). It reads no order."""

from __future__ import annotations

from typing import TypedDict

from .staff import SignedIn


class ShiftBreak(TypedDict):
    start_ms: int
    end_ms: int | None  # null: the break is running


class ShiftTimes(TypedDict):
    """What a correction can change of a shift: how its log keeps it before and after."""

    in_ms: int
    out_ms: int | None  # null: on the clock
    breaks: list[ShiftBreak]


class ClockShift(ShiftTimes):
    """A shift as `pos.timeclock.Shift` writes it: what a manager's `POST`, `PUT` and `DELETE` under
    `/timeclock/shifts` answer."""

    shift_id: str
    staff_id: str
    name: str
    role: str
    state: str  # in | break | out | removed
    closed_by: str  # self | manager | system; empty while it runs
    edited: bool
    removed: bool
    unended: bool  # nobody clocked out of it, and no manager has corrected it yet
    span_ms: int
    break_ms: int
    worked_ms: int


class ClockStanding(TypedDict):
    """`POST /timeclock/punch`: where the person at the clock stands, after the punch where one was made."""

    staff: SignedIn  # the pad's "go on to the floor" signs them in
    breaks_paid: bool
    state: str  # in | break | out
    since_ms: int | None
    now_ms: int
    shift: ClockShift | None  # the one they are on, or the one the punch just closed
    unended: ClockShift | None  # their latest shift of the last days that nobody ended
    punched: str | None  # in | out | break_start | break_end; null for a look


class ShiftLogEntry(TypedDict):
    entry_id: str
    action: str  # in | out | break_start | break_end | auto_out | add | edit | remove
    at_ms: int
    by_id: str
    by: str
    device: str
    reason: str
    before: ShiftTimes | None
    after: ShiftTimes | None


class ShiftWithLog(ClockShift):
    log: list[ShiftLogEntry]


class ClockPerson(TypedDict):
    """What one person's shifts of the stretch come to. A shift taken off is counted in none of it."""

    staff_id: str
    name: str
    role: str
    worked_ms: int
    break_ms: int
    shifts: int
    unended: int
    open: int


class ClockReport(TypedDict):
    """`GET /timeclock/report`: the hours for a stretch of time."""

    since_ms: int
    until_ms: int
    now_ms: int
    breaks_paid: bool
    on_now: list[ClockShift]  # who is on the clock at this moment, whenever their shift began
    people: list[ClockPerson]
    worked_ms: int
    break_ms: int
    unended: int
    shifts: list[ShiftWithLog]  # every shift that began in the stretch
    enabled: bool
    week_starts: str


__all__ = ["ClockReport", "ClockShift", "ClockStanding"]
