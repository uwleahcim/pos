"""The rules of the points, each as it is kept and as it is read: a part of `pos.orders.points`, which says
what the rules mean.

- The limits a rule is held to (`PER_DOLLAR_MOST`, `DAYS_MOST` and the rest), and the words for why a visit
  earned nothing (`OFF`, `OPEN`, `GONE` and the rest).
- A version of the rules (`Rule`), a time or a date that earns at another rate (`Slow`), what points are
  worth (`Spend`) and what they buy (`Reward`): each a frozen value that says itself for the setting and in
  words.
- The reading of each from what is stored or what the app sent (`read_rule`, `read_spend`, `read_rewards`,
  `slow_of`, `date_of`, `yearly_date_of` and the rest): read with care, so that a half-written setting is
  no rule and not an error.

It imports no other part. `held` builds the whole setting of these, `tally` counts by them and `words` says
them on a bill.
"""

from __future__ import annotations

import calendar
from collections.abc import Callable, Iterable, Mapping
from dataclasses import dataclass, replace
from datetime import date, timedelta
from decimal import ROUND_CEILING, ROUND_FLOOR, Decimal, InvalidOperation
from typing import Any

ZERO = Decimal(0)

PER_DOLLAR_MOST = Decimal(100)
WORTH_MOST = Decimal(100)
"""The most 100 points can be worth, in dollars: a dollar a point."""
CENT = Decimal("0.01")
HUNDRED = Decimal(100)
DAYS_LEAST = 30
DAYS_MOST = 365
"""How long points last at most: the days the guest list reads (`pos.orders.guests.LOOK_BACK_DAYS`)."""
VERSIONS_KEPT = 60
"""How many versions of the rules are kept at most; the oldest go first."""
VERSIONS_REACH = 400
"""A version that ended more days ago than this governs no check a guest's points are read off."""
EARLIER_SHOWN = 5
HAND_MOST = 10_000
"""The most points one change by hand gives or takes: past any goodwill, and a slip of the finger stops here."""
HAND_REASON_MAX = 120
"""The most letters of the reason a change by hand is made for."""
FIRST_VISIT_MOST = 10_000
"""The most points a first visit can earn: what one change by hand is held to."""
BACK_MOST = 10_000
"""The most points coming back can earn: what a first visit is held to."""
BACK_DAYS_LEAST = 7
BACK_DAYS_MOST = 365
"""How many days away a guest must have been to earn the bonus for coming back: a week at least, since a
bonus for less is a bonus for every visit, and a year at most, which is as far as the guest list reads."""
BACK_DAYS_USUAL = 60
"""The days away until somebody says another: what the guest list calls stopped coming."""
SLOW_MOST = 4
"""How many slow times (days and hours that earn at another rate) the rules hold."""
TIMES_MOST = Decimal("10")
"""The most times the points a dollar a slow time can earn."""
DATES_MOST = 12
"""How many single dates that earn at another rate the rules hold, beside the slow times."""
DATES_AHEAD = 365
"""How many days after today such a date can be at the most: it is said without its year."""
BILL_DATES = 3
"""How many of the dates to come a bill names at the most, the soonest first: a bill is short."""
YEARLY_MOST = 12
"""How many dates that come back every year the rules hold, beside the single dates."""
YEARLY_BILL_DAYS = 30
"""How many days before it falls a bill starts to name a date that comes back every year."""
DATE_NAME_MOST = 30
"""The most characters of the name a date can carry, which the bill says beside its day."""
SLOW_NAME_MOST = DATE_NAME_MOST
"""The most characters of the name a slow time of the week can carry, which the bill says with its days."""
ONE = Decimal(1)
BILL_LINE = 40
"""The most characters of a slow time named on one line of a bill: the narrowest paper holds 42."""
REWARDS_MOST = 30
"""How many dishes can be listed to be had for points."""
REWARDS_SHOWN = 3
"""How many of the dishes a guest's points get the bill names at most: a bill is short."""
REWARD_POINTS_MOST = 100_000
"""The most points a dish can cost."""
KINDS = ("dine_in", "takeout", "delivery")
"""The kinds of order a rule turns on or off; a bar tab counts with the tables."""
OFF = "off"
OPEN = "open"
OTHER = "other"
WAITS = "waits"
KIND = "kind"
CATERING = "catering"
NOTHING = "nothing"
GONE = "gone"
"""Why a visit earned nothing, for the guest list to say: no rate was set that day; the check is still open;
another guest paid it; nobody said who paid; that kind of order does not earn; catering does not earn;
nothing on it earns (comped, or drinks alone); or its points are older than they last."""


@dataclass(frozen=True)
class Slow:
    """Days and hours on which a check earns at another rate: so many times the points a dollar. The days
    are days of service (a check opened after midnight belongs to the evening before); the hours are by the
    clock on the wall, and none is all day."""

    days: tuple[int, ...]  # of the week, Monday 0 to Sunday 6
    times: Decimal  # how many times the points a dollar
    start: int | None = None  # minutes after midnight; None with `end`: all day
    end: int | None = None  # the first minute that is out again
    on_date: date | None = None  # one day of the calendar in place of `days`: a date that earns more
    every: tuple[int, int] | None = None  # a month and a day in place of `days`: that day of every year
    name: str = ""  # what the owner calls it, "Our birthday", "Early bird": the bill says it; none until typed

    def holds(self, day: date, minute: int | None) -> bool:
        """Whether a check of this day of service, counted at this minute of the clock, earns by it. A
        check with no minute known earns by an all-day one only."""
        if self.every is not None:
            named = day == _falls(self.every, day.year)
        elif self.on_date is not None:
            named = day == self.on_date
        else:
            named = day.weekday() in self.days
        if not named:
            return False
        if self.start is None or self.end is None:
            return True
        return minute is not None and self.start <= minute < self.end

    def stored(self) -> dict[str, Any]:
        stored: dict[str, Any] = {"days": list(self.days), "times": rate_text(self.times)}
        if self.on_date is not None:
            stored = {"date": self.on_date.isoformat(), "times": rate_text(self.times)}
        if self.every is not None:
            stored = {"month": self.every[0], "day": self.every[1], "times": rate_text(self.times)}
        if self.start is not None and self.end is not None:
            stored |= {"from": _clock(self.start), "until": _clock(self.end)}
        if self.name:
            stored["name"] = self.name  # absent until somebody types one
        return stored

    @property
    def is_date(self) -> bool:
        """Whether this is a date, of one year or of every year, and no slow time of the week."""
        return self.on_date is not None or self.every is not None

    @property
    def bare(self) -> Slow:
        """This date or slow time without its name: what it is to the points. Two that differ in their names
        alone earn alike."""
        return replace(self, name="") if self.name else self

    def next_on(self, today: date) -> date | None:
        """The day a date falls on next, `today` or after: its own day for a single date (None once it is
        past), and for one that comes back every year this year's or the next one's. None for a slow time,
        which is no date."""
        if self.every is not None:
            here = _falls(self.every, today.year)
            return here if here >= today else _falls(self.every, today.year + 1)
        return self.on_date if self.on_date is not None and self.on_date >= today else None

    def dated(self, day: date) -> Slow:
        """This date as the single day `day`: how a bill names one that comes back every year, by the
        day it next falls on."""
        return replace(self, on_date=day, every=None)

    def words(self) -> str:
        """In words, as the app says it: "Double points on Mondays", "1.5 times the points every day, 2 PM
        to 5 PM"; for a date, "Double points on Thu, Dec 24"; for one that comes back every year, "Double
        points every Dec 24". A date that carries a name says it beside the day: "Double points on Our
        birthday, Thu, Dec 24". A slow time that carries one says it first: "Early bird: double points on
        Mondays to Thursdays, 4 PM to 6 PM"."""
        if self.name and not self.is_date:
            return f"{self._name_and_rate()} {self._when_said()}"
        return f"{self._days_said()}{self._hours_said()}"

    def _name_and_rate(self) -> str:
        """A slow time's name and what it earns: "Early bird: double points", "Quiet Mondays: 1.5 times the
        points"."""
        rate = self._rate_said()
        return f"{self.name}: {rate[0].lower()}{rate[1:]}"

    def _when_said(self) -> str:
        """A slow time's days and hours after its rate: "on Mondays, 2 PM to 5 PM", "every day"."""
        on = "" if len(set(self.days)) == 7 else "on "
        return f"{on}{days_words(self.days)}{self._hours_said()}"

    def _hours_said(self) -> str:
        if self.start is None or self.end is None:
            return ""
        return f", {clock_words(self.start)} to {clock_words(self.end)}"

    def _rate_said(self) -> str:
        rate = times_words(self.times)
        return f"{rate[0].upper()}{rate[1:]} points"

    def _day_said(self) -> str:
        """The day of a date alone: "Thu, Dec 24", "every Dec 24"."""
        if self.every is not None:
            return f"every {MONTHS_SHORT[self.every[0] - 1]} {self.every[1]}"
        return date_words(self.on_date) if self.on_date is not None else ""

    def _days_said(self) -> str:
        if self.every is not None or self.on_date is not None:
            if self.name:
                return f"{self._rate_said()} on {self.name}, {self._day_said()}"
            return f"{self._rate_said()} {'' if self.every is not None else 'on '}{self._day_said()}"
        on = "" if len(set(self.days)) == 7 else "on "
        return f"{self._rate_said()} {on}{days_words(self.days)}"

    def lines(self) -> tuple[str, ...]:
        """As a bill names it: `words`, where that is one line of any paper (`BILL_LINE` characters at
        most); else the days on one line and the hours on the next ("from 2 PM to 5 PM"), so that no paper
        cuts an hour in two. Days too many for one line are the printer's to wrap, as any line is.

        A date that carries a name and is too long for one line ends its first line with the name, and its
        day and hours are the next ("Triple points on Christmas Eve", "Thu, Dec 24, 5 PM to 9 PM"); where
        the rate and the name are too long for one line together the name has a line of its own ("1.5 times
        the points", "on Customer appreciation day", "Thu, Dec 24"). No paper cuts a name in two.

        A slow time that carries a name and is too long for one line ends its first line with the rate, and
        its days and hours are the next ("Early bird: double points", "Mondays to Thursdays, 4 PM to 6 PM"),
        the hours on a line of their own where those are too long together; where the name and the rate
        are too long for one line the name has a line of its own, over the lines of a slow time with no
        name."""
        said = self.words()
        if len(said) <= BILL_LINE:
            return (said,)
        if self.name and not self.is_date:
            head = self._name_and_rate()
            if len(head) > BILL_LINE:
                return (self.name, *self.bare.lines())
            days = days_words(self.days)
            when = f"{days[0].upper()}{days[1:]}{self._hours_said()}"
            if len(when) <= BILL_LINE or self.start is None or self.end is None:
                return (head, when)
            return (head, f"{days[0].upper()}{days[1:]}", f"from {clock_words(self.start)} to {clock_words(self.end)}")
        if self.name and self.is_date:
            day = f"{self._day_said()}{self._hours_said()}"
            head = f"{self._rate_said()} on {self.name}"
            return (head, day) if len(head) <= BILL_LINE else (self._rate_said(), f"on {self.name}", day)
        if self.start is None or self.end is None:
            return (said,)
        return (self._days_said(), f"from {clock_words(self.start)} to {clock_words(self.end)}")


@dataclass(frozen=True)
class Rule:
    """What earns, from one day on."""

    since: date
    per_dollar: Decimal = ZERO
    alcohol: bool = False
    dine_in: bool = True
    takeout: bool = True
    delivery: bool = True
    catering: bool = True
    by: str = ""
    first_visit: int = 0  # the points a number that is new earns beside its first check's; 0 is none
    slow: tuple[Slow, ...] = ()  # the days and hours that earn at another rate; none until somebody sets one
    back: int = 0  # the points a number earns for coming back after `back_days` away; 0 is none
    back_days: int = BACK_DAYS_USUAL  # how many days on no check make a guest one who comes back
    dates: tuple[Slow, ...] = ()  # the single dates that earn at another rate; none until somebody adds one
    yearly: tuple[Slow, ...] = ()  # the dates that come back every year; none until somebody ticks one

    @property
    def on(self) -> bool:
        return self.per_dollar > ZERO

    def live(self, today: date) -> Rule:
        """These rules as they still matter from `today` on: without the dates that are past. One that
        comes back every year is never past."""
        dates = tuple(one for one in self.dates if one.on_date is not None and one.on_date >= today)
        return self if dates == self.dates else replace(self, dates=dates)

    @property
    def returns(self) -> bool:
        """Whether coming back earns a bonus under these rules: one is set, and checks earn."""
        return self.on and self.back > 0

    def times(self, day: date, minute: int | None) -> Decimal:
        """How many times the points a dollar a check of this day and minute earns: the most of the slow
        times and the dates that hold, never one on top of another; 1 where none does."""
        more = (*self.slow, *self.dates, *self.yearly)
        return max((slow.times for slow in more if slow.holds(day, minute)), default=ONE)

    def named(self, day: date, minute: int | None) -> str:
        """What the owner calls what a check of this day and minute earns more by: the name of a date or a
        slow time that holds for it at the rate it earns (`times`), a single date before one of every year
        and a date before a slow time of the week. None where it earns no more, or by nothing that has a
        name."""
        most = self.times(day, minute)
        held = (*self.dates, *self.yearly, *self.slow)
        return next((one.name for one in held if one.name and one.times == most and one.holds(day, minute)), "")

    @property
    def multiplies(self) -> bool:
        """Whether any day can earn at another rate under these rules: a slow time or a date is set."""
        return bool(self.slow or self.dates or self.yearly)

    @property
    def welcomes(self) -> bool:
        """Whether a first visit earns a bonus under these rules: one is set, and checks earn."""
        return self.on and self.first_visit > 0

    def same_as(self, other: Rule) -> bool:
        """Whether both earn the same, whenever they began and whoever set them, and whatever their dates
        and slow times are called: a name earns nothing."""
        return self._bare().earning() == other._bare().earning()

    def _bare(self) -> Rule:
        if not any(one.name for one in (*self.slow, *self.dates, *self.yearly)):
            return self
        return replace(
            self,
            slow=tuple(one.bare for one in self.slow),
            dates=tuple(one.bare for one in self.dates),
            yearly=tuple(one.bare for one in self.yearly),
        )

    def named_as(self, other: Rule) -> Rule:
        """These rules with their dates and slow times called what `other` calls them: each that `other`
        has too, by its days, hours and rate, takes its name or its having none. A date `other` has not,
        one that is past, keeps its own. How a name is changed without a new version of what earns: it
        earns nothing, so it counts from no day. The slow times stay in the owner's order."""
        names = {one.bare: one.name for one in (*other.slow, *other.dates, *other.yearly)}

        def called(held: tuple[Slow, ...], order: Callable[[Slow], tuple[Any, ...]]) -> tuple[Slow, ...]:
            return tuple(sorted((replace(one, name=names.get(one.bare, one.name)) for one in held), key=order))

        slow = tuple(replace(one, name=names.get(one.bare, one.name)) for one in self.slow)
        dates, yearly = called(self.dates, by_date), called(self.yearly, _by_year)
        if (slow, dates, yearly) == (self.slow, self.dates, self.yearly):
            return self
        return replace(self, slow=slow, dates=dates, yearly=yearly)

    def earning(self) -> dict[str, Any]:
        return {
            "per_dollar": rate_text(self.per_dollar),
            "alcohol": self.alcohol,
            "dine_in": self.dine_in,
            "takeout": self.takeout,
            "delivery": self.delivery,
            "catering": self.catering,
            "first_visit": self.first_visit,
            "slow": [slow.stored() for slow in self.slow],
            "back": self.back,
            "back_days": self.back_days,
            "dates": [one.stored() for one in self.dates],
            "yearly": [one.stored() for one in self.yearly],
        }

    def stored(self) -> dict[str, Any]:
        stored = {"from": self.since.isoformat(), **self.earning(), "by": self.by}
        if not self.first_visit:  # absent until somebody sets one, as it always was
            del stored["first_visit"]
        if not self.slow:
            del stored["slow"]
        if not self.back:  # the same: absent until somebody sets one
            del stored["back"]
        if self.back_days == BACK_DAYS_USUAL:
            del stored["back_days"]
        if not self.dates:  # absent until somebody adds one
            del stored["dates"]
        if not self.yearly:  # absent until somebody ticks one
            del stored["yearly"]
        return stored

    def earns_kind(self, kind: str) -> bool:
        """Whether an order of this kind earns: a delivery, a table (a bar tab with them), or to go."""
        if kind == "delivery":
            return self.delivery
        if kind in ("dine_in", "tab"):
            return self.dine_in
        return self.takeout


def rate_text(rate: Decimal) -> str:
    """A rate as it is written: "1", "1.5", "0.25"."""
    text = format(rate.normalize(), "f")
    return text if text else "0"


def read_rate(value: Any) -> Decimal | None:
    """A rate read: a number from 0 to `PER_DOLLAR_MOST` with two decimals at most. None for anything else."""
    if isinstance(value, bool) or not isinstance(value, int | float | str | Decimal):
        return None
    try:
        rate = Decimal(str(value).strip() or "0")
    except InvalidOperation:
        return None
    if not rate.is_finite() or rate < ZERO or rate > PER_DOLLAR_MOST or rate != rate.quantize(Decimal("0.01")):
        return None
    return rate


def read_rule(held: Any) -> Rule | None:
    """One stored version, read with care: a hand-edited or half-written one is no rule."""
    if not isinstance(held, Mapping):
        return None
    try:
        since = date.fromisoformat(str(held.get("from") or ""))
    except ValueError:
        return None
    rate = read_rate(held.get("per_dollar", "0"))
    if rate is None:
        return None
    return Rule(
        since=since,
        per_dollar=rate,
        alcohol=held.get("alcohol") is True,
        dine_in=held.get("dine_in") is not False,
        takeout=held.get("takeout") is not False,
        delivery=held.get("delivery") is not False,
        catering=held.get("catering") is not False,
        by=" ".join(str(held.get("by") or "").split())[:120],
        first_visit=read_bonus(held.get("first_visit")) or 0,
        slow=_slows_held(held.get("slow")),
        back=read_bonus(held.get("back"), BACK_MOST) or 0,
        back_days=read_away(held.get("back_days")) or BACK_DAYS_USUAL,
        dates=_dates_held(held.get("dates")),
        yearly=_yearly_held(held.get("yearly")),
    )


def _clock(minutes: int) -> str:
    """Minutes after midnight as the clock says them: "14:00"; "24:00" for the end of the day."""
    return f"{minutes // 60:02d}:{minutes % 60:02d}"


DAY_NAMES = ("Mondays", "Tuesdays", "Wednesdays", "Thursdays", "Fridays", "Saturdays", "Sundays")


def days_words(days: Iterable[int]) -> str:
    """Days of the week (Monday 0 to Sunday 6) as a line says them: "Mondays", "Mondays and Tuesdays",
    "Mondays, Wednesdays and Fridays"; three or more in a row are "Mondays to Thursdays", and all seven
    "every day"."""
    found = sorted({day for day in days if 0 <= day <= 6})
    if len(found) == 7:
        return "every day"
    names = [DAY_NAMES[day] for day in found]
    if len(found) >= 3 and found[-1] - found[0] == len(found) - 1:
        return f"{names[0]} to {names[-1]}"
    if len(names) <= 1:
        return "".join(names)
    return f"{', '.join(names[:-1])} and {names[-1]}"


DAYS_SHORT = ("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun")
MONTHS_SHORT = ("Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec")


def date_words(day: date) -> str:
    """One day of the calendar as a line says it: "Thu, Dec 24". Short, so that it fits one line of any
    paper behind any rate, and with no year: a date that earns more is within a year (`DATES_AHEAD`)."""
    return f"{DAYS_SHORT[day.weekday()]}, {MONTHS_SHORT[day.month - 1]} {day.day}"


def clock_words(minutes: int) -> str:
    """Minutes after midnight as a line says an hour: "2 PM", "2:30 PM", "12 AM"; the end of the day is
    "midnight"."""
    if minutes >= 24 * 60:
        return "midnight"
    hour, minute = divmod(minutes, 60)
    return f"{hour % 12 or 12}{f':{minute:02d}' if minute else ''} {'AM' if hour < 12 else 'PM'}"


def _minutes(value: Any) -> int | None:
    """An hour of the clock read, "14:00" or "9:30", as minutes after midnight; "24:00" is the end of the
    day. None for anything else."""
    if not isinstance(value, str):
        return None
    hour, colon, minute = value.strip().partition(":")
    if not colon or not hour.isdigit() or not minute.isdigit() or len(hour) > 2 or len(minute) != 2:
        return None
    at = int(hour) * 60 + int(minute)
    return at if int(minute) < 60 and at <= 24 * 60 else None


def _times(value: Any) -> Decimal | None:
    """How many times the points read: above 1, `TIMES_MOST` at most, two decimals at most. None for
    anything else."""
    times = read_rate(value)
    if times is None or not ONE < times <= TIMES_MOST:
        return None
    return times


Names = Mapping[tuple[Any, ...], str]
"""The names the dates in force carry, for a save that says nothing of names (`names_held`)."""


def _name(value: Any, *, kept: bool = False, of: str = "a date", most: int = DATE_NAME_MOST) -> str:
    """The name of a date or a slow time read: what was typed with its spaces put right, `most` characters
    at the most (`DATE_NAME_MOST`, `SLOW_NAME_MOST`); none for no name. ValueError, with the sentence a
    manager reads, for what is no text or is too long; a stored one (`kept`) is cut and left out instead,
    so that its date or slow time stands."""
    if value is None:
        return ""
    if not isinstance(value, str):
        if kept:
            return ""
        raise ValueError(f"{of}'s name is text, {most} characters at the most")
    name = " ".join(value.split())
    if len(name) > most:
        if not kept:
            raise ValueError(f"{of}'s name is {most} characters at the most")
        name = name[:most].rstrip()
    return name


def _name_keys(one: Slow) -> tuple[tuple[Any, ...], ...]:
    """What the name of a date goes by, the closest first: its kind (of one year, or of every year), its
    day of the year and its hours; its kind and its day; its day alone, whichever kind it is. None for a
    slow time of the week: its name is kept another way (`slow_names_kept`)."""
    if one.every is not None:
        kind, day = "every", one.every
    elif one.on_date is not None:
        kind, day = "date", (one.on_date.month, one.on_date.day)
    else:
        return ()
    return ((kind, *day, one.start, one.end), (kind, *day), day)


def names_held(rule: Rule | None) -> Names:
    """The names the dates of these rules carry, by what a name goes by (`_name_keys`; the first of a day
    that has one, a date of one year before one of every year): what a date keeps where a save says
    nothing of names."""
    names: dict[tuple[Any, ...], str] = {}
    for one in (*rule.dates, *rule.yearly) if rule is not None else ():
        for key in _name_keys(one) if one.name else ():
            names.setdefault(key, one.name)
    return names


def slow_names_kept(read: Iterable[Slow], was: Iterable[Slow]) -> tuple[Slow, ...]:
    """These slow times, read from a save that says nothing of their names (a screen from before those),
    each with the name it had in `was`, so that such a screen takes no name away: the name of the slow
    time of its days and hours; and where its hours were changed there, the name of its days, where one
    slow time of those days is left with a name nobody took. A name goes to one slow time at the most:
    none is said twice, and none goes to a slow time it was not typed for. One whose days were changed
    has none, and neither has one of two that share their days once the hours of both were changed."""
    left = [one for one in was if one.name]
    found = [one.bare for one in read]
    for place, one in enumerate(found):
        same = next(
            (held for held in left if (held.days, held.start, held.end) == (one.days, one.start, one.end)), None
        )
        if same is not None:
            found[place] = replace(one, name=same.name)
            left.remove(same)
    for place, one in enumerate(found):
        of_days = [] if one.name else [held for held in left if held.days == one.days]
        if len(of_days) == 1:
            found[place] = replace(one, name=of_days[0].name)
            left.remove(of_days[0])
    return tuple(found)


def _named(one: Slow, held: Mapping[str, Any], names: Names | None, *, kept: bool = False) -> Slow:
    """A date or a slow time just read with the name it carries: the one said with it (`name`), read as
    `_name` reads it; and where `names` are given, a save from a screen that knows of no names, the one
    the date of its day has, so that such a screen takes no name away (a slow time has none then, and
    `slow_names_kept` gives it the one it had)."""
    if names is None:
        of, most = ("a date", DATE_NAME_MOST) if one.is_date else ("a slow time", SLOW_NAME_MOST)
        name = _name(held.get("name"), kept=kept, of=of, most=most)
    else:
        name = next((names[key] for key in _name_keys(one) if key in names), "")
    return replace(one, name=name) if name else one


def _once(found: Iterable[Slow]) -> list[Slow]:
    """None twice: of the ones that are the same day, hours and rate, one is kept, and one with a name
    before one without."""
    kept: dict[Slow, Slow] = {}
    for one in found:
        if one.bare not in kept or (one.name and not kept[one.bare].name):
            kept[one.bare] = one
    return list(kept.values())


def slow_of(held: Any, *, named: bool = True, kept: bool = False) -> Slow:
    """One slow time read, or ValueError with the sentence a manager reads. Its name is the one said with
    it (`_named`), and none where `named` is false: a save that says nothing of the names of its slow
    times. `kept` is for what is stored: a name that is none is left out and its slow time stands."""
    names: Names | None = None if named else {}
    if not isinstance(held, Mapping):
        raise ValueError("a slow time is its days, its hours and how many times the points")
    days = held.get("days")
    if (
        not isinstance(days, list | tuple)
        or not days
        or any(isinstance(day, bool) or not isinstance(day, int) or not 0 <= day <= 6 for day in days)
    ):
        raise ValueError("a slow time names at least one day of the week, Monday 0 to Sunday 6")
    times = _times(held.get("times"))
    if times is None:
        raise ValueError(
            f"a slow time earns more than 1 and at most {rate_text(TIMES_MOST)} times the points, to two decimals"
        )
    start, end = held.get("from"), held.get("until")
    if start is None and end is None:
        return _named(Slow(tuple(sorted(set(days))), times), held, names, kept=kept)
    start, end = _minutes(start), _minutes(end)
    if start is None or end is None or start >= end:
        raise ValueError("a slow time's hours are from and until by the clock, as 14:00, from before until")
    return _named(Slow(tuple(sorted(set(days))), times, start, end), held, names, kept=kept)


def date_of(held: Any, names: Names | None = None, *, kept: bool = False) -> Slow:
    """One date that earns more read, or ValueError with the sentence a manager reads. Its name is the one
    said with it; where `names` are given it keeps the one its day has (`_named`). `kept` is for what is
    stored: a name that is none is left out and its date stands."""
    if not isinstance(held, Mapping):
        raise ValueError("a date that earns more is its date, its hours and how many times the points")
    try:
        day = date.fromisoformat(held["date"]) if isinstance(held.get("date"), str) else None
    except ValueError:
        day = None
    if day is None:
        raise ValueError("a date that earns more is a day of the calendar, as 2026-12-24")
    times = _times(held.get("times"))
    if times is None:
        raise ValueError(
            f"a date earns more than 1 and at most {rate_text(TIMES_MOST)} times the points, to two decimals"
        )
    start, end = held.get("from"), held.get("until")
    if start is None and end is None:
        return _named(Slow((), times, on_date=day), held, names, kept=kept)
    start, end = _minutes(start), _minutes(end)
    if start is None or end is None or start >= end:
        raise ValueError("a date's hours are from and until by the clock, as 14:00, from before until")
    return _named(Slow((), times, start, end, on_date=day), held, names, kept=kept)


def by_date(one: Slow) -> tuple[Any, ...]:
    """The order dates are kept and named in: the soonest first, the earlier hours first on one day."""
    return (one.on_date, one.start or 0, one.end or 0, one.times, one.name)


def dates_of(asked: Any, today: date, names: Names | None = None) -> tuple[Slow, ...]:
    """The dates a manager saves today, or ValueError with the sentence they read: each a date that earns
    more (`date_of`), within `DATES_AHEAD` days, `DATES_MOST` at the most. One that is past is left out
    and not refused: it can earn nothing under rules that count from today, and a list read before midnight
    may be saved after. The soonest first, none twice. `names` are for a save that says nothing of names:
    each date then keeps the one its day has."""
    if not isinstance(asked, list | tuple):
        raise ValueError(f"dates that earn more are a list of {DATES_MOST} at most")
    read = [date_of(one, names) for one in asked]
    found = sorted(_once(one for one in read if one.on_date is not None and one.on_date >= today), key=by_date)
    if len(found) > DATES_MOST:
        raise ValueError(f"dates that earn more are a list of {DATES_MOST} at most")
    if any(one.on_date > today + timedelta(days=DATES_AHEAD) for one in found if one.on_date is not None):
        raise ValueError("a date that earns more is within a year from today")
    return tuple(found)


def _dates_held(held: Any) -> tuple[Slow, ...]:
    """The stored dates, read with care: one that is no date is left out, and so is what is past
    `DATES_MOST`."""
    found = []
    for one in held if isinstance(held, list | tuple) else ():
        try:
            found.append(date_of(one, kept=True))
        except ValueError:
            continue
    return tuple(sorted(_once(found), key=by_date)[:DATES_MOST])


def _falls(every: tuple[int, int], year: int) -> date:
    """The day of `year` a month and a day fall on. February 29 falls on the 28th in a year that has none:
    a date that comes back every year comes back every year."""
    month, day = every
    if (month, day) == (2, 29) and not calendar.isleap(year):
        return date(year, 2, 28)
    return date(year, month, day)


def yearly_date_of(held: Any, names: Names | None = None, *, kept: bool = False) -> Slow:
    """One date that comes back every year read, or ValueError with the sentence a manager reads. Its name
    is read as a single date's is (`date_of`)."""
    if not isinstance(held, Mapping):
        raise ValueError("a date that comes back every year is its month, its day and how many times the points")
    month, day = held.get("month"), held.get("day")
    if (
        not isinstance(month, int)
        or not isinstance(day, int)
        or isinstance(month, bool)
        or isinstance(day, bool)
        or not 1 <= month <= 12
        or not 1 <= day <= calendar.monthrange(2024, month)[1]
    ):
        raise ValueError("a date that comes back every year is a month and a day of it, as month 12 and day 24")
    times = _times(held.get("times"))
    if times is None:
        raise ValueError(
            f"a date earns more than 1 and at most {rate_text(TIMES_MOST)} times the points, to two decimals"
        )
    start, end = held.get("from"), held.get("until")
    if start is None and end is None:
        return _named(Slow((), times, every=(month, day)), held, names, kept=kept)
    start, end = _minutes(start), _minutes(end)
    if start is None or end is None or start >= end:
        raise ValueError("a date's hours are from and until by the clock, as 14:00, from before until")
    return _named(Slow((), times, start, end, every=(month, day)), held, names, kept=kept)


def _by_year(one: Slow) -> tuple[Any, ...]:
    """The order the dates that come back every year are kept in: by the calendar, January first."""
    return (one.every, one.start or 0, one.end or 0, one.times, one.name)


def yearly_of(asked: Any, names: Names | None = None) -> tuple[Slow, ...]:
    """The dates that come back every year as a manager saves them, or ValueError with the sentence they
    read: each a month and a day (`yearly_date_of`), `YEARLY_MOST` at the most. By the calendar, none
    twice. `names` are for a save that says nothing of names, as for the single dates (`dates_of`)."""
    if not isinstance(asked, list | tuple):
        raise ValueError(f"dates that come back every year are a list of {YEARLY_MOST} at most")
    found = sorted(_once(yearly_date_of(one, names) for one in asked), key=_by_year)
    if len(found) > YEARLY_MOST:
        raise ValueError(f"dates that come back every year are a list of {YEARLY_MOST} at most")
    return tuple(found)


def _yearly_held(held: Any) -> tuple[Slow, ...]:
    """The stored dates that come back every year, read with care: one that is none is left out, and so
    is what is past `YEARLY_MOST`."""
    found = []
    for one in held if isinstance(held, list | tuple) else ():
        try:
            found.append(yearly_date_of(one, kept=True))
        except ValueError:
            continue
    return tuple(sorted(_once(found), key=_by_year)[:YEARLY_MOST])


def _slows_held(held: Any) -> tuple[Slow, ...]:
    """The stored slow times, read with care: one that is no slow time is left out, and so is what is past
    `SLOW_MOST`."""
    found = []
    for one in held if isinstance(held, list | tuple) else ():
        try:
            found.append(slow_of(one, kept=True))
        except ValueError:
            continue
    return tuple(found[:SLOW_MOST])


def read_bonus(value: Any, most: int = FIRST_VISIT_MOST) -> int | None:
    """A bonus read, for a first visit or for coming back: a whole number of points from 0 to `most`. None
    for anything else."""
    if isinstance(value, bool) or not isinstance(value, int) or not 0 <= value <= most:
        return None
    return value


def read_away(value: Any) -> int | None:
    """The days away that make a guest one who comes back, read: a whole number from `BACK_DAYS_LEAST` to
    `BACK_DAYS_MOST`. None for anything else."""
    if isinstance(value, bool) or not isinstance(value, int) or not BACK_DAYS_LEAST <= value <= BACK_DAYS_MOST:
        return None
    return value


@dataclass(frozen=True)
class Spend:
    """What points are worth when they are spent, and how. Not kept in versions: a discount that spends
    points carries the worth it was given at (`pos.orders.spend`), so a change moves no check already rung."""

    worth: Decimal = ZERO  # the dollars 100 points take off a check; 0 is off
    alcohol: bool = False  # whether points take money off alcoholic drinks too
    pin: bool = True  # whether spending asks for a manager's PIN
    by: str = ""
    since: date | None = None  # the day it was last saved

    @property
    def on(self) -> bool:
        return self.worth > ZERO

    def about(self) -> dict[str, Any]:
        return {"on": self.on, "worth": rate_text(self.worth), "alcohol": self.alcohol, "pin": self.pin}

    def stored(self) -> dict[str, Any]:
        return {
            "worth": rate_text(self.worth),
            "alcohol": self.alcohol,
            "pin": self.pin,
            "by": self.by,
            "since": self.since.isoformat() if self.since is not None else None,
        }

    def amount_of(self, points: int) -> Decimal:
        """What so many points take off, in dollars: rounded down to the cent."""
        return money_of(points, self.worth)

    def points_for(self, amount: Decimal) -> int:
        """The fewest points that take `amount` off."""
        return points_for(amount, self.worth)


def money_of(points: int, worth: Decimal) -> Decimal:
    """What `points` take off where 100 of them are worth `worth` dollars, rounded down to the cent."""
    if points <= 0 or worth <= ZERO:
        return ZERO
    return (Decimal(points) * worth / HUNDRED).quantize(CENT, rounding=ROUND_FLOOR)


def points_for(amount: Decimal, worth: Decimal) -> int:
    """The fewest points that take `amount` off where 100 of them are worth `worth` dollars."""
    if amount <= ZERO or worth <= ZERO:
        return 0
    return int((amount * HUNDRED / worth).to_integral_value(rounding=ROUND_CEILING))


def read_spend(held: Any) -> Spend:
    """The stored `spend`, read with care: anything in it that cannot be read is as if it was never set."""
    if not isinstance(held, Mapping):
        return Spend()
    worth = read_rate(held.get("worth", "0"))
    try:
        since = date.fromisoformat(str(held.get("since") or ""))
    except ValueError:
        since = None
    return Spend(
        worth=worth if worth is not None and worth <= WORTH_MOST else ZERO,
        alcohol=held.get("alcohol") is True,
        pin=held.get("pin") is not False,
        by=" ".join(str(held.get("by") or "").split())[:120],
        since=since,
    )


@dataclass(frozen=True)
class Reward:
    """A dish a guest can trade points for: the dish (`item`, the menu's code for it), the one size of it
    that is meant (`variant`, a size's id) or any size (empty), and how many points one of it costs. `name`
    and `size` are what the menu called them when the reward was saved, for a dish that has left the menu
    since."""

    item: str
    points: int
    variant: str = ""
    name: str = ""
    size: str = ""

    @property
    def id(self) -> str:
        """What a screen and a check call this reward: its size's id, or its dish's code for any size."""
        return self.variant or self.item

    def is_of(self, item: Any, variant: Any) -> bool:
        """Whether a line of this dish in this size is one this reward pays for."""
        return item == self.item and (not self.variant or variant == self.variant)

    def stored(self) -> dict[str, Any]:
        return {"item": self.item, "variant": self.variant, "points": self.points, "name": self.name, "size": self.size}


def _reward(held: Any) -> Reward | None:
    """One stored reward, read with care: None for what is none."""
    if not isinstance(held, Mapping):
        return None
    item, points = held.get("item"), held.get("points")
    if not isinstance(item, str) or not item or isinstance(points, bool) or not isinstance(points, int):
        return None
    if not 0 < points <= REWARD_POINTS_MOST:
        return None
    return Reward(
        item=item,
        points=points,
        variant=str(held.get("variant") or ""),
        name=" ".join(str(held.get("name") or "").split())[:120],
        size=" ".join(str(held.get("size") or "").split())[:120],
    )


def read_rewards(held: Any) -> tuple[Reward, ...]:
    """The stored `rewards`, each once (the first of two that are the same dish and size)."""
    found: dict[str, Reward] = {}
    for reward in map(_reward, held if isinstance(held, list) else ()):
        if reward is not None:
            found.setdefault(reward.id, reward)
    return tuple(found.values())[:REWARDS_MOST]


def times_words(times: Decimal) -> str:
    """How a rate of so many times the points is called: "double", "triple", "1.5 times the"."""
    if times == 2:
        return "double"
    if times == 3:
        return "triple"
    return f"{rate_text(times)} times the"
