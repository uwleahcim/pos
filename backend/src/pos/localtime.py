"""The restaurant's own clock. Menu hours, order numbers and "today" are the location's local time
(`POS_TIMEZONE`, America/New_York unless set), whatever zone the hub or the cloud runs in."""

from __future__ import annotations

import os
from datetime import date, datetime, time, timedelta
from zoneinfo import ZoneInfo


def zone() -> ZoneInfo:
    return ZoneInfo(os.environ.get("POS_TIMEZONE", "America/New_York"))


def now() -> datetime:
    return datetime.now(zone())


def today() -> date:
    return now().date()


def day_of(wall_ms: int) -> date:
    """The local calendar day a wall-clock stamp (milliseconds since the epoch) falls on."""
    return datetime.fromtimestamp(wall_ms / 1000, zone()).date()


FIRST_DAY, LAST_DAY = date(1900, 1, 1), date(2999, 12, 31)
"""The first and the last day a call may name. The calendar goes on to the year 9999 and back to the year 1,
and stops: its last day has no morning after it (`service_day`), and its first has no week before it to hold
beside it (`pos.orders.sales.comparison`). A report asked for one of them failed inside the hub (500). No
restaurant has a day near either, so the days the hub reckons with end long before the calendar does, with
room on both sides for whatever is added to a day or taken from it."""


def a_day(named: str) -> date:
    """The day a call names ("2026-11-21"), read where it comes in. ValueError for what is no day, as
    `date.fromisoformat` says it, and for a day outside `FIRST_DAY`..`LAST_DAY`: whoever reads a day from a
    call reads it here, and refuses in its own words what this does not take."""
    day = date.fromisoformat(named)
    if not FIRST_DAY <= day <= LAST_DAY:
        raise ValueError(f"a day is from {FIRST_DAY.year} to {LAST_DAY.year}")
    return day


def minute_of(wall_ms: int) -> int:
    """How many minutes after local midnight a wall-clock stamp (milliseconds since the epoch) falls: what
    the clock on the wall reads then."""
    at = datetime.fromtimestamp(wall_ms / 1000, zone())
    return at.hour * 60 + at.minute


def clock_words(at: datetime) -> str:
    """The time of day as people here say it: "6:05 PM". Whatever the hub writes for somebody to read has it so,
    a paper, a text to a customer, a sentence a screen shows (docs/one-look.md, "One clock, one way to write a
    day"). What a screen is told and works with (a booking's "18:30") is no such words."""
    return f"{at.hour % 12 or 12}:{at:%M} {'AM' if at.hour < 12 else 'PM'}"


def time_words(wall_ms: int) -> str:
    """The same of a wall-clock stamp (milliseconds since the epoch), on the restaurant's clock."""
    return clock_words(datetime.fromtimestamp(wall_ms / 1000, zone()))


def day_words(day: date) -> str:
    """A day as people here write it, with its weekday: "Sat, Nov 21"."""
    return f"{day:%a}, {day:%b} {day.day}"


def start_ms(day: date) -> int:
    """The wall-clock stamp (milliseconds since the epoch) at which a local calendar day begins."""
    return int(datetime.combine(day, time.min, zone()).timestamp() * 1000)


def noon_ms(day: date) -> int:
    """The wall-clock stamp (milliseconds since the epoch) of noon on a local calendar day: a moment to hand a
    screen for a day that is known and a time that is not. Whatever the screen's own clock is off by, it
    names that day, and it is in that day's service."""
    return int(datetime.combine(day, time(12), zone()).timestamp() * 1000)


NIGHT_ENDS = time(4, 0)
"""When a night's service is over for sure. What was set "for tonight" (a number left on a dish) stops then,
not at midnight: a bar still pouring at half past twelve keeps its counts until it has closed."""


def service_day(day: date) -> tuple[int, int]:
    """The wall-clock stamps (milliseconds since the epoch) a day's service runs between: from `NIGHT_ENDS`
    that morning to `NIGHT_ENDS` the next. A check opened at half past midnight belongs to the evening
    before, and is found under it."""
    start = datetime.combine(day, NIGHT_ENDS, zone())
    end = datetime.combine(day + timedelta(days=1), NIGHT_ENDS, zone())
    return int(start.timestamp() * 1000), int(end.timestamp() * 1000)


def service_day_of(wall_ms: int) -> date:
    """The day whose service a wall-clock stamp (milliseconds since the epoch) falls in: the calendar day,
    or the one before for a stamp earlier than `NIGHT_ENDS` in the morning."""
    at = datetime.fromtimestamp(wall_ms / 1000, zone())
    return at.date() if at.time() >= NIGHT_ENDS else at.date() - timedelta(days=1)


def night_end(at: datetime | None = None) -> datetime:
    """The next time the location's clock reads `NIGHT_ENDS`: when what was set for tonight clears."""
    at = (at or now()).astimezone(zone())
    end = datetime.combine(at.date(), NIGHT_ENDS, zone())
    return end if at < end else datetime.combine(at.date() + timedelta(days=1), NIGHT_ENDS, zone())
