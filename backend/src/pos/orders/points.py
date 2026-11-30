"""Points: what the guest who pays a check earns on it (docs/points.md).

A guest is a phone number (`pos.orders.guests`), and the money of a check is one guest's, the one who pays
(`payer_of`). Where the owner set a rate, that guest earns points on the check: so many a dollar of what it
came to before tax, charges and tips, less comps and discounts. Nothing is kept for it: a guest's points
are read off the same orders as the guest list, so they are right whatever happened to a check afterwards.
A check that was reopened and changed earns what it comes to now; one voided earns nothing; one whose
payer is said afterwards earns for that guest from then on.

The rules are the owner's, and all of them are a setting (`points`, Location › Points):

- how many points a dollar earns (`per_dollar`; 0, as it is until somebody sets it, is off: nobody earns);
- what earns: tables, to-go orders, deliveries, catering orders, each on or off, and whether alcoholic
  drinks earn (the lines taxed as alcohol, `pos.orders.sales.class_net`; off unless turned on);
- how long points last (`days`): a check's points count for that many days from its day, a year at most,
  since that is as far back as the guest list reads.

A rule set counts from the day it was saved: every save that changes what earns is kept as a version with
its first day (`from`), and a check earns by the version in force on the day it counts on. So a rate
changed today moves no points already earned. How long points last is one figure for all of them.

A check earns once it is closed: an open one is still being rung, and says so. Points are whole: what a
check earns is rounded down.

Spending (`Spend`, the `spend` of the same setting; `pos.orders.spend` puts it on a check): where the owner
set what points are worth (`worth`, the dollars 100 points take off; 0, as it is until somebody sets it, is
off: nobody spends), the points of the guest whose number is on a check take money off it as a discount,
which every report shows as one. Nothing comes off alcoholic drinks unless the owner said so (`alcohol`),
and a manager's PIN is asked for unless the owner said otherwise (`pin`).

Nothing is kept for spending either. A guest's count is read off their checks each time (`tally`): what
their closed checks earned, less what the discounts on their checks spent, the oldest points first, so the
ones that run out soonest go first. Points spent follow what the discount takes off now: a check that was
voided, a discount that was taken off or a dish that left the check give the points back by themselves. A
count never goes below nothing.

On the bill (`on_bill` of the same setting, off until somebody turns it on; `bill_words`): the guest's bill
says how many points the guest who pays has, what they are worth where points can be spent, and what the
check earns. A count and no number, like the staff's screens; and on the bills of a table that pays on
several checks, what the checks earn and no count.

Asking for a number (`ask_number` of the same setting, off until somebody turns it on; `ask_words`): the
bill of a check with no guest on it, no number typed and nobody seated who left one, says what the check
would earn somebody who gave a number, so that they give it. The check earns nobody anything by it: the
words are an invitation, and the points are earned once a number is on the check.

A dish for points (`Reward`, the `rewards` of the same setting, none until somebody lists one;
`pos.orders.rewards` puts one on a check): the owner lists dishes and what each costs in points, and a guest
trades that many points for one of the dish. On the check it is a discount called Points on that dish, like
points spent any other way, so every report shows it; its cost is the points the owner typed, whatever the
dish costs in money.

Those dishes on the bill (`rewards_on_bill` of the same setting, off until somebody turns it on;
`reward_words`): the guest's bill names the listed dishes the points of the guest who pays already get, or
says how many more points the nearest one takes. Words only, like the count: no trade is made by them, and
they name no alcoholic drink whatever points pay for (the hub leaves those out before it asks for the words).

A first visit (`first_visit` of the rules, 0 until somebody sets it: nobody gets one): a number that is
new earns that many points beside what its check earns, once. New means the number was on no check of an
earlier day: typed on no closed order, and seated on no check (`pos.orders.guests.seen_on` reads both off
what the hub has, however old). The bonus goes with the first check of that first day that is the guest's
to pay, once it is closed, where it came to more than nothing, and to more than alcoholic drinks alone
where drinks earn nothing; it is earned on that check's day by the rules of that day, and lasts as long as
any points. Nothing is kept for it either (`first_visit_of`): a
first check voided or reopened takes its bonus with it, and gives it back when it is closed again.

Coming back (`back` of the rules, 0 until somebody sets it: nobody gets one; `back_days`, 60 until somebody
says another): a number that was here before and then on no check for that many days earns that many points
beside what its check earns, the day it comes back. Away means what new means: typed on no closed order and
seated on no check, on any of those days (`pos.orders.guests.seen_on`, which reads two years of them where
this is set). The bonus goes with the first check of that day that is the guest's to pay, as the bonus for
a first visit does and under the same conditions, by the rules of that day; and as often as the guest stays
away that long. Never beside the bonus for a first visit: a number that is new was not away. Nothing is
kept for it either (`back_visits_of`). What waits today for a number that is away is read the same way
(`back_waiting`): the guest list says it beside the guest, and nothing is sent to anybody.
And what a check of today would earn a guest who is back (`back_due`): the order that carries their number
says it to whoever takes it.

A slow time (`Slow`, the `slow` of the rules, none until somebody sets one): on the days of the week and in
the hours the owner picks, a check earns so many times the points a dollar (`Rule.times`, `Points.times`),
by its day of service and the minute it counts at. The most of the slow times that hold, never one on top
of another. Only what is no alcoholic drink is multiplied (`Points.made`), and no catering order is.

A date that earns more (the `dates` of the rules, a list of its own beside `slow`, none until somebody adds
one): a single day of the calendar, a snow day or a quiet holiday, on which a check earns so many times the
points a dollar, all day or in some hours. It is a `Slow` with a date in place of days of the week, and
counts with the slow times in every way: the most that holds, drinks and catering left out. A date that is
past is dead weight in the rules from then on: it is left out of the next version (`Rule.live`), and stays
in the versions that governed its day.

A date that comes back every year (the `yearly` of the rules, a list of its own again, none until somebody
ticks one): a month and a day, the day the restaurant opened or Christmas Eve, on which a check earns more
in every year, as a date does in its one. A `Slow` with `every` in place of a date. It is never past, so no
version drops it; February 29 counts on the 28th in a year that has none. A list of its own so that a
screen from before it, which saves `dates` whole, leaves it alone.

Slow days on the bill (`slow_on_bill` of the same setting, off until somebody turns it on; `Slow.lines`,
`Points.slow_said`): a bill that says what its check earns also names the slow times of the rules in force
on the day it prints, a line each ("Double points on Mondays"), so a guest hears of them on any day. Not
the ones that hold for the check itself, which says "Double points today"; and none on the bill of a check
a slow time gives nothing more: a catering order, or alcoholic drinks alone. Words only, like the rest.
The dates to come are named after them, the soonest first and `BILL_DATES` at the most ("Double points on
Thu, Dec 24"), up to the day before; on the day itself the check that earns by one says "today". One that
comes back every year is named among them as the day it next falls on, and only in the `YEARLY_BILL_DAYS`
days before it: a bill in January has nothing to say of next Christmas.

A name (`Slow.name`; docs/points.md, "A name for a date" and "A name for a slow time"): a date, and a slow
time of the week, can carry what the owner calls it, `DATE_NAME_MOST` and `SLOW_NAME_MOST` characters at the
most; none until one is typed. The bills that name them say it: a date's beside its day ("Double points on
Snow day, Fri, Nov 20"), a slow time's first ("Early bird: double points on Mondays to Thursdays, 4 PM to
6 PM"), and the check that earns by one says it beside "today" (`Rule.named`: a date's before a slow
time's). A name earns nothing (`Rule.same_as`) and makes no version of the rules (`Rule.named_as`). A save
says whether it speaks of names (`names` for the dates, `slow_names` for the slow times); one from a screen
that knows of none takes none away (`names_held`, `slow_names_kept`).

By hand (`pos.point_changes`, `POST /reports/guests/{phone}/points`): a manager gives a guest points, or
takes some away, with a reason. These are the one thing about points that is kept, since no check says them:
each change is written down with who made it and why, and is never changed or taken out afterwards. In a
count they stand beside the checks (`tally`, `changes`): points given are earned on the day they were given
and last as long as a check's; points taken come off like points spent, the oldest first.
"""

from __future__ import annotations

import calendar
from collections.abc import Callable, Iterable, Mapping, Sequence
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
        dates, yearly = called(self.dates, _by_date), called(self.yearly, _by_year)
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


def _rate(value: Any) -> Decimal | None:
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


def _rule(held: Any) -> Rule | None:
    """One stored version, read with care: a hand-edited or half-written one is no rule."""
    if not isinstance(held, Mapping):
        return None
    try:
        since = date.fromisoformat(str(held.get("from") or ""))
    except ValueError:
        return None
    rate = _rate(held.get("per_dollar", "0"))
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
        first_visit=_bonus(held.get("first_visit")) or 0,
        slow=_slows_held(held.get("slow")),
        back=_bonus(held.get("back"), BACK_MOST) or 0,
        back_days=_away(held.get("back_days")) or BACK_DAYS_USUAL,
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
    times = _rate(value)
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


def _by_date(one: Slow) -> tuple[Any, ...]:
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
    found = sorted(_once(one for one in read if one.on_date is not None and one.on_date >= today), key=_by_date)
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
    return tuple(sorted(_once(found), key=_by_date)[:DATES_MOST])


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
    whole = all(isinstance(one, int) and not isinstance(one, bool) for one in (month, day))
    if not whole or not 1 <= month <= 12 or not 1 <= day <= calendar.monthrange(2024, month)[1]:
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


def _bonus(value: Any, most: int = FIRST_VISIT_MOST) -> int | None:
    """A bonus read, for a first visit or for coming back: a whole number of points from 0 to `most`. None
    for anything else."""
    if isinstance(value, bool) or not isinstance(value, int) or not 0 <= value <= most:
        return None
    return value


def _away(value: Any) -> int | None:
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


def _spend(held: Any) -> Spend:
    """The stored `spend`, read with care: anything in it that cannot be read is as if it was never set."""
    if not isinstance(held, Mapping):
        return Spend()
    worth = _rate(held.get("worth", "0"))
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


def _rewards(held: Any) -> tuple[Reward, ...]:
    """The stored `rewards`, each once (the first of two that are the same dish and size)."""
    found: dict[str, Reward] = {}
    for reward in map(_reward, held if isinstance(held, list) else ()):
        if reward is not None:
            found.setdefault(reward.id, reward)
    return tuple(found.values())[:REWARDS_MOST]


@dataclass(frozen=True)
class Points:
    """The rules as they stand: every version, the oldest first, how long points last, what they are
    worth when spent, and the dishes that can be had for them."""

    rules: tuple[Rule, ...] = ()
    days: int = DAYS_MOST
    spend: Spend = Spend()
    on_bill: bool = False  # whether the guest's bill says their points (`bill_words`)
    ask_number: bool = False  # whether the bill of a check with no guest asks for a number (`ask_words`)
    rewards: tuple[Reward, ...] = ()  # the dishes a guest can trade points for (`pos.orders.rewards`)
    rewards_on_bill: bool = False  # whether the guest's bill names the dishes their points get (`reward_words`)
    slow_on_bill: bool = False  # whether a bill that says what its check earns names the slow times (`slow_said`)

    @classmethod
    def of(cls, setting: Mapping[str, Any] | None) -> Points:
        """The setting `points` read; anything in it that is no rule is left out."""
        held = (setting or {}).get("rules")
        rules = sorted(
            (rule for rule in map(_rule, held if isinstance(held, list) else ()) if rule is not None),
            key=lambda rule: rule.since,
        )
        days = (setting or {}).get("days")
        if isinstance(days, bool) or not isinstance(days, int) or not DAYS_LEAST <= days <= DAYS_MOST:
            days = DAYS_MOST
        return cls(
            tuple(rules),
            days,
            _spend((setting or {}).get("spend")),
            (setting or {}).get("on_bill") is True,
            (setting or {}).get("ask_number") is True,
            _rewards((setting or {}).get("rewards")),
            (setting or {}).get("rewards_on_bill") is True,
            (setting or {}).get("slow_on_bill") is True,
        )

    def stored(self) -> dict[str, Any]:
        stored: dict[str, Any] = {"rules": [rule.stored() for rule in self.rules], "days": self.days}
        if self.spend.since is not None:  # as it always was until somebody sets what points are worth
            stored["spend"] = self.spend.stored()
        if self.on_bill:  # likewise: absent until somebody turns it on
            stored["on_bill"] = True
        if self.ask_number:
            stored["ask_number"] = True
        if self.rewards:  # likewise: absent until somebody lists a dish
            stored["rewards"] = [reward.stored() for reward in self.rewards]
        if self.rewards_on_bill:  # and absent until somebody turns it on
            stored["rewards_on_bill"] = True
        if self.slow_on_bill:  # the same
            stored["slow_on_bill"] = True
        return stored

    def reward(self, ident: Any) -> Reward | None:
        """The reward a screen or a check calls `ident`, or None."""
        return next((reward for reward in self.rewards if reward.id == ident), None)

    def on(self, day: date) -> Rule | None:
        """The rules in force on a day: the newest version that began by then. None before the first."""
        found = None
        for rule in self.rules:
            if rule.since > day:
                break
            found = rule
        return found

    @property
    def ever(self) -> bool:
        """Whether some version earns: there can be points to show."""
        return any(rule.on for rule in self.rules)

    @property
    def welcomes(self) -> bool:
        """Whether some version gives a bonus for a first visit: there can be one to find."""
        return any(rule.welcomes for rule in self.rules)

    def welcome(self, visit: Any) -> int:
        """What this visit earns its guest for being their first, were it that (`first_visit_of` says
        whether it is): the bonus of the rules of its day, where the check is theirs to pay, is closed and
        came to more than nothing. Whatever the check itself earns, a kind of order that earns nothing
        included: the bonus is for the number. But not for alcoholic drinks alone where drinks earn
        nothing: no points go with a check of nothing but drinks until the owner says drinks earn."""
        rule = self.on(visit.day)
        if rule is None or not rule.welcomes or not _carries(rule, visit):
            return 0
        return rule.first_visit

    @property
    def returns(self) -> bool:
        """Whether some version gives a bonus for coming back: there can be one to find."""
        return any(rule.returns for rule in self.rules)

    def returned(self, visit: Any) -> int:
        """What this visit earns its guest for coming back, were it the day they did (`back_visits_of`
        says whether it is): the bonus of the rules of its day, under what a first visit's goes with
        (`welcome`): the check is theirs to pay, is closed, and came to more than nothing and to more than
        alcoholic drinks alone where drinks earn nothing."""
        rule = self.on(visit.day)
        if rule is None or not rule.returns or not _carries(rule, visit):
            return 0
        return rule.back

    def counts(self, day: date, today: date) -> bool:
        """Whether points of a check of `day` still count on `today`."""
        return 0 <= (today - day).days < self.days

    def good_until(self, day: date) -> date:
        """The last day on which points of a check of `day` count."""
        return day + timedelta(days=self.days - 1)

    def earned(self, visit: Any, today: date) -> tuple[int, str]:
        """What this visit (`pos.orders.guests.Visit`) earns its guest as of `today`, and why nothing when
        it is nothing (one of the words at the head of this file; empty when it earns)."""
        points, why = self.made(visit)
        if points and not self.counts(visit.day, today):
            return 0, GONE
        return points, why

    def made(self, visit: Any) -> tuple[int, str]:
        """What this visit earned its guest on its day, whether or not those points still count, and why
        nothing when it is nothing."""
        rule = self.on(visit.day)
        if rule is None or not rule.on:
            return 0, OFF
        if not visit.paid:
            return 0, WAITS if visit.waits else OTHER
        if not visit.closed:
            return 0, OPEN
        if visit.catering and not rule.catering:
            return 0, CATERING
        if not rule.earns_kind(visit.kind):
            return 0, KIND
        # what is no alcoholic drink, and the drinks where those earn: a slow time multiplies the first
        # alone, so no drink ever earns more for the hour it was poured in
        food = max(visit.net - visit.alcohol, ZERO)
        drinks = max(min(visit.alcohol, visit.net), ZERO) if rule.alcohol else ZERO
        counted = (food * self.times(visit) + drinks) * rule.per_dollar
        points = int(counted.to_integral_value(rounding=ROUND_FLOOR))
        if points <= 0:
            return 0, NOTHING
        return points, ""

    def times(self, visit: Any) -> Decimal:
        """How many times the points a dollar this visit earns by the rules of its day: more than 1 on a
        slow day or hour the owner set (`Rule.times`), by the day of service and the minute the visit
        counts at. A catering order earns the plain rate whenever it is for: it is booked ahead, and no
        slow evening is filled by it. So does a check of alcoholic drinks alone: a slow time multiplies
        what is no alcoholic drink (`made`), and such a check has nothing else."""
        rule = self.on(visit.day)
        if rule is None or not rule.multiplies or visit.catering or visit.net - visit.alcohol <= ZERO:
            return ONE
        return rule.times(visit.day, getattr(visit, "minute", None))

    def date_name(self, visit: Any) -> str:
        """What the owner calls the date or the slow time this visit earns more by (`Rule.named`), for its
        bill to say beside "today"; none where it earns no more (`times`), or by nothing that has a name."""
        if self.times(visit) <= ONE:
            return ""
        rule = self.on(visit.day)
        return rule.named(visit.day, getattr(visit, "minute", None)) if rule is not None else ""

    def slow_said(self, visit: Any, today: date) -> tuple[str, ...]:
        """What the bill of this visit says of the slow times, where the bills name them (`slow_on_bill`):
        each slow time of the rules in force `today`, the day the bill prints, as `Slow.lines` names it (a
        line, or two where it has hours and is long), in the owner's order and none twice. Today's rules
        whatever day the check is of: the lines are about the days to come.

        Where the check itself earns at a slow time's rate its bill says so ("Double points today"), and
        the slow times that hold for it are not named again. Nothing for a check a slow time gives nothing
        more, a catering order or alcoholic drinks alone (`times`): the line would promise that guest what
        is not so. `visit` None is a bill of no check, the sample: every slow time.

        After them the dates that earn more, of the same rules: the ones after today, the soonest first
        and `BILL_DATES` at the most ("Double points on Thu, Dec 24"). Today's own is not named: the check
        that earns by it says "today", and for any other it is as good as over. One that comes back every
        year is named with them as the day it next falls on after today, in the `YEARLY_BILL_DAYS` days
        before that day and not earlier.

        Nothing where nobody earns today, or no slow time or date is set. Whether the bill says what its
        check earns at all, so that there is something to say this under, is for whoever asks."""
        rule = self.on(today)
        if not self.slow_on_bill or rule is None or not rule.on:
            return ()
        slows = rule.slow
        dates = tuple(one for one in rule.dates if one.on_date is not None and one.on_date > today)
        # the ones that come back every year, each as the day it next falls on, once that day is near
        tomorrow = today + timedelta(days=1)
        coming = ((one, one.next_on(tomorrow)) for one in rule.yearly)
        near = today + timedelta(days=YEARLY_BILL_DAYS)
        dates += tuple(one.dated(day) for one, day in coming if day is not None and day <= near)
        if visit is not None:
            if visit.catering or visit.net - visit.alcohol <= ZERO:
                return ()
            if self.times(visit) > ONE:
                minute = getattr(visit, "minute", None)
                slows = tuple(slow for slow in slows if not slow.holds(visit.day, minute))
                dates = tuple(one for one in dates if not one.holds(visit.day, minute))
        named = dict.fromkeys(slow.lines() for slow in (*slows, *sorted(dates, key=_by_date)[:BILL_DATES]))
        return tuple(line for lines in named for line in lines)

    def about(self, today: date) -> dict[str, Any]:
        """The rules in force today, for whoever reads a guest's points: whether anybody earns (`on`),
        whether there can be points at all (`ever`), what earns, how long points last, what they are
        worth when spent (`spend`: `on`, `worth`, `alcohol`, `pin`), whether the bill says them
        (`on_bill`), whether the bill of a check with no guest asks for a number (`ask_number`), and
        whether the guest's bill names the dishes their points get (`rewards_on_bill`), and whether a bill
        that says what its check earns names the slow times (`slow_on_bill`). `first_visit` is the bonus a
        number that is new earns on its first check; 0 is none, and none is given while nobody earns.
        `back` is the bonus a number earns for coming back after `back_days` on no check; 0 is none too.
        `dates` are the single dates that earn more, today's and the ones to come: one that is past is
        said no more. `yearly` are the dates that come back every year, each a `month` and a `day`."""
        rule = self.on(today)
        now = (rule if rule is not None else Rule(today)).live(today)
        return {
            "on": now.on,
            "ever": self.ever,
            **now.earning(),
            "days": self.days,
            "spend": self.spend.about(),
            "on_bill": self.on_bill,
            "ask_number": self.ask_number,
            "rewards_on_bill": self.rewards_on_bill,
            "slow_on_bill": self.slow_on_bill,
            # a manager can give a guest points or take some away, and what one change is held to
            "by_hand": {"most": HAND_MOST, "reason_max": HAND_REASON_MAX},
        }

    def setting(self, today: date) -> dict[str, Any]:
        """The setting as Location › Points reads it: the rules in force today, since when (`from`) and who
        set them (`by`), since when anything earned at all (`since`), the versions before (`earlier`, the
        newest first, each with its last day), the dishes that can be had for points (`rewards`: each one's
        `id`, `item`, `variant`, `points`, and the `name` and `size` it was saved under; the hub says them
        by the menu of today, `pos.orders.rewards.named`), and what a save is held to."""
        rule = self.on(today)
        first = next((one.since for one in self.rules if one.on), None)
        earlier = []
        for at, one in enumerate(self.rules):
            after = self.rules[at + 1] if at + 1 < len(self.rules) else None
            if one is rule or after is None or one.since > today:
                continue
            earlier.append({**one.stored(), "until": (after.since - timedelta(days=1)).isoformat()})
        return {
            **self.about(today),
            "from": rule.since.isoformat() if rule is not None else None,
            "by": rule.by if rule is not None else "",
            "since": first.isoformat() if first is not None else None,
            "earlier": list(reversed(earlier))[:EARLIER_SHOWN],
            "today": today.isoformat(),
            "per_dollar_most": rate_text(PER_DOLLAR_MOST),
            "days_least": DAYS_LEAST,
            "days_most": DAYS_MOST,
            # who last set what points are worth and when, and what a save of it is held to
            "spend_by": self.spend.by,
            "spend_since": self.spend.since.isoformat() if self.spend.since is not None else None,
            "worth_most": rate_text(WORTH_MOST),
            # the dishes to be had for points, and what a list of them is held to
            "rewards": [{"id": reward.id, **reward.stored()} for reward in self.rewards],
            "rewards_most": REWARDS_MOST,
            "reward_points_most": REWARD_POINTS_MOST,
            # the most a first visit can earn
            "first_visit_most": FIRST_VISIT_MOST,
            # how many slow times the rules hold, and the most times the points one can earn
            "slow_most": SLOW_MOST,
            "times_most": rate_text(TIMES_MOST),
            # the most coming back can earn, and the fewest and the most days away it can ask for
            "back_most": BACK_MOST,
            "back_days_least": BACK_DAYS_LEAST,
            "back_days_most": BACK_DAYS_MOST,
            # how many single dates the rules hold, and how many days ahead one can be
            "dates_most": DATES_MOST,
            "dates_ahead": DATES_AHEAD,
            # how many dates that come back every year they hold, and how long before one a bill names it
            "yearly_most": YEARLY_MOST,
            "yearly_bill_days": YEARLY_BILL_DAYS,
            # the most characters of the name a date can carry: how a screen knows this hub keeps names
            "date_name_most": DATE_NAME_MOST,
            # and of the name a slow time of the week can carry: how it knows the hub keeps those too
            "slow_name_most": SLOW_NAME_MOST,
        }

    def saved(self, data: Mapping[str, Any], *, today: date, by: str = "") -> Points:
        """The rules after a manager saved `data` today: `per_dollar`, what earns and `days`, each left out
        staying as it is. What earns counts from today: a version of its own, in place of one saved earlier
        today, and none at all when nothing about earning changed. `worth`, `spend_alcohol` and `spend_pin`
        are what points are worth when spent and how (`Spend`), each left out staying as it is too; they
        count from now, for the points spent from now. `on_bill` is whether the bill says the guest's
        points, and `ask_number` whether the bill of a check with no guest asks for a number, each from
        the next bill printed. `rewards` is the whole list of dishes to be had for points, as `Reward`s
        that were weighed against the menu already (`pos.orders.rewards.listed`); left out, the list stays
        as it is. `rewards_on_bill` is whether the guest's bill names the dishes their points get, from the
        next bill printed. `first_visit` is the bonus a number that is new earns on its first check (0 is
        none): it is part of what earns, so it counts from today like the rate, for the first checks of
        today and after, and is kept while the rate is 0, when it gives nothing. `slow_on_bill` is whether
        a bill that says what its check earns names the slow times, from the next bill printed. `back` is
        the bonus a number earns for coming back (0 is none) and `back_days` how many days away that
        takes: part of what earns as well, so they count from today, for the checks of today and after.
        `dates` is the whole list of single dates that earn more (`dates_of`): part of what earns too.
        Left out, the ones still to come stay; a date that is past is kept by no save, and its passing
        alone makes no version. `yearly` is the whole list of dates that come back every year
        (`yearly_of`): part of what earns as well, and left out it stays as it is. A date of either list
        can carry a `name`, which the bill says beside its day. `names` true is a save that says the names
        of its dates: one that says none has none. Without it (a screen from before names) a date keeps the
        name the date of its day has, so such a screen takes no name away. A slow time of `slow` can
        carry a `name` too, which the bill says with its days; `slow_names` true is a save that says the
        names of its slow times, and without it (a screen from before those) a slow time keeps the name it
        had (`slow_names_kept`). A name earns nothing: where only names changed there is no new
        version, and the rules in force carry them from now. Raises ValueError on a bad value."""
        spend = self._spend_saved(data, today=today, by=by)
        on_bill = self.on_bill if data.get("on_bill") is None else data["on_bill"]
        if not isinstance(on_bill, bool):
            raise ValueError("on_bill is true or false")
        ask_number = self.ask_number if data.get("ask_number") is None else data["ask_number"]
        if not isinstance(ask_number, bool):
            raise ValueError("ask_number is true or false")
        rewards = self.rewards if data.get("rewards") is None else tuple(data["rewards"])
        if not all(isinstance(reward, Reward) for reward in rewards):
            raise ValueError("rewards is a list of dishes and what each costs in points")
        rewards_on_bill = self.rewards_on_bill if data.get("rewards_on_bill") is None else data["rewards_on_bill"]
        if not isinstance(rewards_on_bill, bool):
            raise ValueError("rewards_on_bill is true or false")
        slow_on_bill = self.slow_on_bill if data.get("slow_on_bill") is None else data["slow_on_bill"]
        if not isinstance(slow_on_bill, bool):
            raise ValueError("slow_on_bill is true or false")
        now = self.on(today)
        was = now if now is not None else Rule(today)
        rate = was.per_dollar
        if data.get("per_dollar") is not None:
            read = _rate(data["per_dollar"])
            if read is None:
                raise ValueError(
                    f"points a dollar is a number from 0 to {rate_text(PER_DOLLAR_MOST)}, to two decimals; 0 is off"
                )
            rate = read
        switches: dict[str, bool] = {}
        for name in ("alcohol", *KINDS, "catering"):
            value = data.get(name)
            if value is None:
                value = getattr(was, name)
            if not isinstance(value, bool):
                raise ValueError(f"{name} is true or false")
            switches[name] = value
        if rate > ZERO and not any(switches[kind] for kind in KINDS):
            raise ValueError("pick at least one kind of order that earns, or set the points a dollar to 0")
        bonus = was.first_visit
        if data.get("first_visit") is not None:
            read = _bonus(data["first_visit"])
            if read is None:
                raise ValueError(
                    f"points for a first visit is a whole number from 0 to {FIRST_VISIT_MOST:,}; 0 is none"
                )
            bonus = read
        back = was.back
        if data.get("back") is not None:
            read = _bonus(data["back"], BACK_MOST)
            if read is None:
                raise ValueError(f"points for coming back is a whole number from 0 to {BACK_MOST:,}; 0 is none")
            back = read
        away = was.back_days
        if data.get("back_days") is not None:
            read = _away(data["back_days"])
            if read is None:
                raise ValueError(f"days away is a whole number of days, from {BACK_DAYS_LEAST} to {BACK_DAYS_MOST}")
            away = read
        days = self.days if data.get("days") is None else data["days"]
        if isinstance(days, bool) or not isinstance(days, int) or not DAYS_LEAST <= days <= DAYS_MOST:
            raise ValueError(f"points last a whole number of days, from {DAYS_LEAST} to {DAYS_MOST}")
        says_slow_names = data.get("slow_names")
        if says_slow_names is not None and not isinstance(says_slow_names, bool):
            raise ValueError("slow_names is true or false")
        slow = was.slow
        if data.get("slow") is not None:
            asked = data["slow"]
            if not isinstance(asked, list | tuple) or len(asked) > SLOW_MOST:
                raise ValueError(f"slow times are a list of {SLOW_MOST} at most")
            slow = tuple(slow_of(one, named=says_slow_names is True) for one in asked)
            if not says_slow_names:
                # a screen from before their names says none: each slow time keeps the name it had
                slow = slow_names_kept(slow, was.slow)
        says_names = data.get("names")
        if says_names is not None and not isinstance(says_names, bool):
            raise ValueError("names is true or false")
        # a screen from before names says none: each of its dates keeps the name its day has
        names = None if says_names else names_held(was)
        dates = was.live(today).dates if data.get("dates") is None else dates_of(data["dates"], today, names)
        yearly = was.yearly if data.get("yearly") is None else yearly_of(data["yearly"], names)
        wanted = Rule(
            today,
            rate,
            by=" ".join(by.split())[:120],
            first_visit=bonus,
            slow=slow,
            back=back,
            back_days=away,
            dates=dates,
            yearly=yearly,
            **switches,
        )
        # what was saved for a day still to come has no say once today's is saved
        rules = [rule for rule in self.rules if rule.since < today]
        before = rules[-1] if rules else None
        if before is None:
            # a bonus, a slow time or a date typed before a rate is kept for when one is set
            kept = wanted.first_visit or wanted.back or away != BACK_DAYS_USUAL or wanted.multiplies
            if wanted.on or kept:
                rules.append(wanted)
        elif not wanted.same_as(before.live(today)):
            rules.append(wanted)
        else:
            # nothing about earning changed: the rules in force stand, and call their dates and their slow
            # times what was typed
            rules[-1] = before.named_as(wanted)
        return Points(_pruned(rules, today), days, spend, on_bill, ask_number, rewards, rewards_on_bill, slow_on_bill)

    def _spend_saved(self, data: Mapping[str, Any], *, today: date, by: str) -> Spend:
        """What points are worth after this save: as it was where nothing about it was said or changed."""
        was = self.spend
        worth = was.worth
        if data.get("worth") is not None:
            read = _rate(data["worth"])
            if read is None or read > WORTH_MOST:
                raise ValueError(
                    f"what 100 points are worth is an amount from 0 to {rate_text(WORTH_MOST)} dollars; 0 is off"
                )
            worth = read
        switches: dict[str, bool] = {}
        for name, said in (("alcohol", "spend_alcohol"), ("pin", "spend_pin")):
            value = data.get(said)
            if value is None:
                value = getattr(was, name)
            if not isinstance(value, bool):
                raise ValueError(f"{said} is true or false")
            switches[name] = value
        if (worth, switches["alcohol"], switches["pin"]) == (was.worth, was.alcohol, was.pin):
            return was
        return Spend(worth=worth, by=" ".join(by.split())[:120], since=today, **switches)


def _carries(rule: Rule, visit: Any) -> bool:
    """Whether a bonus can go with this visit's check under the rules of its day: it is the guest's to
    pay, is closed, and came to more than nothing; and to more than alcoholic drinks alone where drinks
    earn nothing, since no points go with a check of nothing but drinks until the owner says drinks earn."""
    if not visit.paid or not visit.closed:
        return False
    return visit.net - (ZERO if rule.alcohol else visit.alcohol) > ZERO


def _pruned(rules: Sequence[Rule], today: date) -> tuple[Rule, ...]:
    """The versions that can still govern a check whose points are read: the one in force
    `VERSIONS_REACH` days ago and every later one, `VERSIONS_KEPT` at most."""
    reach = today - timedelta(days=VERSIONS_REACH)
    first = 0
    for at, rule in enumerate(rules):
        if rule.since <= reach:
            first = at
    return tuple(rules[first:][-VERSIONS_KEPT:])


@dataclass
class Tally:
    """A guest's points as they stand: how many, of those the ones that stop counting first, and how many
    they spent of the ones they earned."""

    points: int = 0
    next_day: date | None = None  # the last day the oldest of them count
    next_points: int = 0
    spent: int = 0

    def add(self, points: int, until: date) -> None:
        if points <= 0:
            return
        self.points += points
        if self.next_day is None or until < self.next_day:
            self.next_day, self.next_points = until, points
        elif until == self.next_day:
            self.next_points += points

    def next(self) -> dict[str, Any] | None:
        if self.next_day is None:
            return None
        return {"points": self.next_points, "until": self.next_day.isoformat()}


def spent_on(visit: Any) -> int:
    """The points this guest spent on this visit: what the discount that spends points takes off its check
    now, in points (`pos.orders.guests.Visit.spent`), where it is the points of this guest's number."""
    spent = getattr(visit, "spent", 0)
    return spent if spent > 0 and getattr(visit, "spender", "") == visit.phone else 0


Seen = Sequence[tuple[date, str]]
"""The first checks a number was ever on, each as its day of service and its order
(`pos.orders.guests.seen_on`): what says whether a check is the number's first."""


def first_visit_of(visits: Iterable[Any], rules: Points, today: date, seen: Seen | None) -> tuple[Any, int] | None:
    """The one of these visits of one guest that earns the bonus for a first visit, and the bonus; None
    where none does. `seen` are the first checks the number was ever on; None, for whoever was not told
    them, finds no bonus: nobody is taken for new on no evidence.

    The visit is one of the number's first day: no check of `seen` is of an earlier day (its own check
    apart). Of that day's it is the first that can carry a bonus (`Points.welcome`): the guest's to pay,
    closed, come to more than nothing, and more than alcoholic drinks alone where drinks earn nothing. A
    visit whose day is still to come is none yet. The bonus is the one of the rules of that day, so a
    number that was here before a bonus was set gets none, then or later."""
    if seen is None or not rules.welcomes:
        return None
    first = None
    for visit in visits:
        if visit.day > today or rules.welcome(visit) <= 0:
            continue
        if any(day < visit.day and order_id != visit.order_id for day, order_id in seen):
            continue
        if first is None or (visit.day, visit.opened_ms, visit.order_id) < (first.day, first.opened_ms, first.order_id):
            first = visit
    return (first, rules.welcome(first)) if first is not None else None


def back_reach(today: date) -> date:
    """The first day whose checks can say whether a visit the guest list reads was a coming back: the
    year the list reads, and before it the most days away the rules can ask for."""
    return today - timedelta(days=DAYS_MOST + BACK_DAYS_MOST)


def back_visits_of(visits: Iterable[Any], rules: Points, today: date, seen: Seen | None) -> list[tuple[Any, int]]:
    """The ones of these visits of one guest that earn the bonus for coming back, each with its bonus,
    the earliest first; none where none does. `seen` are the checks the number was on: its first ones and
    every one since `back_reach` (`pos.orders.guests.seen_on` with `since`); None, for whoever was not
    told them, finds no bonus.

    A visit earns it where the number was on a check of an earlier day and on none of the days just before
    the visit's, as many as the rules of the visit's day ask for (`Rule.back_days`): the last check before
    it is that many days back or more. A number with no earlier check is new, not back, and its bonus is
    the one for a first visit. Of a day's visits the bonus goes with the first that can carry one
    (`Points.returned`), one a day. A visit whose day is still to come is none yet."""
    if seen is None or not rules.returns:
        return []
    days = sorted({day for day, _ in seen})
    found: dict[date, Any] = {}
    for visit in visits:
        if visit.day > today or rules.returned(visit) <= 0:
            continue
        before = max((day for day in days if day < visit.day), default=None)
        rule = rules.on(visit.day)
        if before is None or rule is None or (visit.day - before).days < rule.back_days:
            continue
        first = found.get(visit.day)
        if first is None or (visit.opened_ms, visit.order_id) < (first.opened_ms, first.order_id):
            found[visit.day] = visit
    return [(found[day], rules.returned(found[day])) for day in sorted(found)]


def back_waiting(rules: Points, today: date, seen: Seen | None) -> tuple[int, int] | None:
    """The bonus for coming back that waits for a number today, and how many days it has been away; None
    where none waits. `seen` are the checks the number was on, as `back_visits_of` takes them; None, for
    whoever was not told them, finds none.

    One waits where the rules in force today give one (`Rule.returns`), the number was on a check before,
    and on none for as many days as those rules ask for (`Rule.back_days`), today among them: what
    `back_visits_of` finds for a check of today that can carry a bonus. A number on no check ever is new,
    and what waits for it is the bonus for a first visit. Nothing is kept for it and nothing is promised by
    it: a check of a later day earns what the rules of its own day give."""
    rule = rules.on(today)
    if seen is None or rule is None or not rule.returns:
        return None
    last = max((day for day, _ in seen if day <= today), default=None)
    if last is None or (today - last).days < rule.back_days:
        return None
    return rule.back, (today - last).days


def back_due(visits: Iterable[Any], rules: Points, today: date, seen: Seen | None) -> tuple[int, int] | None:
    """The bonus for coming back that a check of today would earn this guest, and how many days they were
    away before today; None where it would earn none. `visits` are the guest's own and `seen` the checks
    their number was on, as `back_visits_of` takes them; None, for whoever was not told them, finds none.

    It is what whoever takes the guest's order can tell them (`back_waiting` is what whoever rings them up
    can): the rules in force today give a bonus, the number was on a check of an earlier day and on none
    for as many days before today as those rules ask for, and no check of today earned it already. So a
    guest who sat down today, or had a beer at the bar that could carry no bonus, still has one due: it
    goes with the first check of the day they pay that can carry it (`Points.returned`). Nothing is kept
    for it and nothing is promised by it."""
    rule = rules.on(today)
    if seen is None or rule is None or not rule.returns:
        return None
    before = max((day for day, _ in seen if day < today), default=None)
    if before is None or (today - before).days < rule.back_days:
        return None
    if any(visit.day == today for visit, _ in back_visits_of(visits, rules, today, seen)):
        return None
    return rule.back, (today - before).days


def first_due(visits: Iterable[Any], rules: Points, today: date, seen: Seen | None) -> int | None:
    """The bonus for a first visit that a check of today would earn this number; None where it would earn
    none. `visits` are the number's own and `seen` the first checks it was ever on, as `first_visit_of`
    takes them; None, for whoever was not told them, finds none: nobody is taken for new on no evidence.

    It is what whoever takes a new guest's order can tell them, as `back_due` is for a guest who is back:
    the rules in force today give a bonus, the number was on no check of an earlier day, and no check of
    today earned it already. So a number with an order still open today, or a beer at the bar that could
    carry no bonus, still has one due: it goes with the first check of the day they pay that can carry it
    (`Points.welcome`). Never beside the bonus for coming back: a number that is new was not away. Nothing
    is kept for it and nothing is promised by it."""
    rule = rules.on(today)
    if seen is None or rule is None or not rule.welcomes:
        return None
    if any(day < today for day, _ in seen):
        return None
    if first_visit_of(visits, rules, today, seen) is not None:
        return None
    return rule.first_visit


def tally(
    visits: Iterable[Any], rules: Points, today: date, changes: Iterable[Any] = (), seen: Seen | None = None
) -> Tally:
    """What these visits of one guest come to in points as of `today`: what each earned on its day, less
    what the guest spent, the oldest points that still counted on the day of the spending first. Points
    spent that no points of that day cover (a check that earned them was voided since) are let go: a count
    is never below nothing. A visit whose day is still to come (an order for next week) earns nothing yet;
    points spent on it are spent.

    `changes` are what a manager gave this guest or took from them by hand (`pos.point_changes`: each has
    its `day` and its `points`, more than nothing given and less than nothing taken). Points given count
    like a check's of that day, for as long; points taken come off like points spent that day, the oldest
    first, and are no points the guest spent (`Tally.spent`).

    `seen` are the first checks this number was ever on (`first_visit_of`): told them, the count holds the
    bonus of the guest's first visit, earned on that check's day like its own points; and, where they
    reach back far enough (`back_visits_of`), the bonus of each time the guest came back."""
    lots: list[list[Any]] = []  # each check's points: its day, the last day they count, how many are left
    spends: list[tuple[date, bool, int]] = []  # the day, whether a manager took them, how many
    visits = list(visits)
    welcome = first_visit_of(visits, rules, today, seen)
    if welcome is not None:
        lots.append([welcome[0].day, rules.good_until(welcome[0].day), welcome[1]])
    for back, bonus in back_visits_of(visits, rules, today, seen):
        lots.append([back.day, rules.good_until(back.day), bonus])
    for visit in visits:
        if visit.day <= today:
            points, _ = rules.made(visit)
            if points > 0:
                lots.append([visit.day, rules.good_until(visit.day), points])
        spent = spent_on(visit)
        if spent:
            spends.append((getattr(visit, "spent_day", None) or visit.day, False, spent))
    for change in changes:
        if change.points > 0 and change.day <= today:
            lots.append([change.day, rules.good_until(change.day), change.points])
        elif change.points < 0:
            spends.append((change.day, True, -change.points))
    lots.sort(key=lambda lot: lot[0])
    out = Tally()
    for day, by_hand, points in sorted(spends):
        for lot in lots:
            if lot[0] > day:
                break
            if lot[1] < day or not lot[2]:
                continue
            took = min(lot[2], points)
            lot[2] -= took
            points -= took
            if not by_hand:
                out.spent += took
            if not points:
                break
    for _, until, left in lots:
        if until >= today:
            out.add(left, until)
    return out


FOR_A_FIRST_VISIT = "for a first visit"
"""What the bill calls the bonus, wherever it says one."""
FOR_COMING_BACK = "for coming back"
"""And what it calls the bonus of a guest who was away."""


def times_words(times: Decimal) -> str:
    """How a rate of so many times the points is called: "double", "triple", "1.5 times the"."""
    if times == 2:
        return "double"
    if times == 3:
        return "triple"
    return f"{rate_text(times)} times the"


def _slow_line(times: Decimal, past: bool, named: str = "") -> tuple[str, ...]:
    """The line a bill says where its check earns at a slow time's rate: "Double points today"; "that day"
    on the copy of a closed check, and on the bill of a check that counts on another day than today's
    (`past`). Where the date it earns by carries a name (`named`) the line says it, "Triple points today:
    Our birthday"; on a line of its own where both are too long for one."""
    if times <= ONE:
        return ()
    words = times_words(times)
    said = f"{words[0].upper()}{words[1:]} points {'that day' if past else 'today'}"
    if not named:
        return (said,)
    return (f"{said}: {named}",) if len(said) + 2 + len(named) <= BILL_LINE else (said, named)


def _points(count: int, more: bool = False) -> str:
    return f"{count:,} {'more ' if more else ''}point{'' if count == 1 else 's'}"


def bill_words(
    *,
    name: str = "",
    has: int = 0,
    worth: Decimal = ZERO,
    left: bool = False,
    earns: int = 0,
    closed: bool = False,
    several: str = "",
    first: int = 0,
    times: Decimal = ONE,
    today: bool = True,
    slow: Sequence[str] = (),
    back: int = 0,
    named: str = "",
) -> tuple[str, ...]:
    """What the guest's bill says about points, a line each; nothing where there is nothing to say.

    `name` is the guest who pays the check, as it is written there (may be empty); `has` how many points
    they have now; `worth` the dollars 100 points take off where points can be spent (0 where they cannot:
    nothing is said of money then); `left` whether this check spends some of their points, so the count is
    what is left; `earns` what the check earns them (0: nothing is said), and `closed` whether it has
    earned it already. `first` is the bonus the check earns them beside that for being their first (0 where
    it is not, or no bonus is set): said on a line of its own under what the check earns, so a guest reads
    what the bonus is for. `back` is the bonus the check earns them for coming back after the days away
    the owner set (0 where it does not): said where and as the one for a first visit is, "for coming
    back"; a check is never both, and the first visit's is said where both are passed. `times` is how many
    times the points a dollar the check earns where it falls in a slow time the owner set (1 where it does
    not): said on a line of its own, last, where the check earns.
    `named` is what the owner calls the date it earns that by, where it is a date with a name: said on
    that line, "Triple points today: Our birthday".
    `today` is whether the check counts on the day the bill is printed: an order for a later day says "that
    day". `slow` are the lines that name the slow times, where the location's bills do
    (`Points.slow_said`): said under those, where the bill says what the check earns, and not otherwise.

    `several` is where the check's other checks are, on a bill of a table that pays on several checks ("at
    this table", "on this tab", "on this order"). Every one of those bills carries the words and only one
    of them is the guest's, so they say what the checks earn and for whom, and neither "you" nor how many
    points the guest has: a count says roughly what a guest spent in a year, and is theirs to read.

    Words only, and no number of anybody's: the bill's right-hand column is money and adds up."""
    # the bonus the check carries, and what it is for: a first visit, or coming back
    first, what = (max(first, 0), FOR_A_FIRST_VISIT) if first > 0 else (max(back, 0), FOR_COMING_BACK)
    also = (f"and {_points(first, more=True)} {what}",) if first else ()
    also += (*_slow_line(times, closed or not today, named), *slow) if earns > 0 else ()
    if several:
        whom = f"The checks {several} {'earned' if closed else 'earn'} {name or 'a guest'}"
        if earns <= 0:
            return (f"{whom} {_points(first)} {what}",) if first else ()
        return (f"{whom} {_points(earns)}", *also)
    who, verb = (name, "has") if name else ("You", "have")
    lines: list[str] = []
    if has > 0:
        lines.append(f"{who} {verb} {_points(has)}{' left' if left else ''}")
        money = money_of(has, worth)
        if money > ZERO:
            lines.append(f"worth ${money:,.2f} off a check")
        if earns > 0:
            lines.append(
                f"This check earned {_points(earns)}" if closed else f"This check earns {_points(earns, more=True)}"
            )
            lines.extend(also)
        elif first:
            earned = f"earned {_points(first)}" if closed else f"earns {_points(first, more=True)}"
            lines.append(f"This check {earned} {what}")
    elif earns > 0 or first:
        earned = f"{who} {'earned' if closed else 'earns' if name else 'earn'}"
        if earns > 0:
            lines.append(f"{earned} {_points(earns)} on this check")
            lines.extend(also)
        else:
            lines.append(f"{earned} {_points(first)} {what}")
    return tuple(lines)


def ask_words(
    *,
    earns: int = 0,
    worth: Decimal = ZERO,
    closed: bool = False,
    several: str = "",
    first: int = 0,
    times: Decimal = ONE,
    today: bool = True,
    slow: Sequence[str] = (),
    named: str = "",
) -> tuple[str, ...]:
    """What the bill of a check with no guest on it says, where the location's bills ask for a number: what
    the check would earn somebody who gave one, what those points take off a later check where points can
    be spent, and the asking itself. Nothing where the check would earn nothing: there is nothing to offer.

    `earns` is what the check comes to in points by the rules of its day, `worth` the dollars 100 points
    take off (0 where points cannot be spent: nothing is said of money then), `closed` whether the check is
    closed, so that it would have earned and the number is for next time. `first` is the bonus a number
    that is new would earn beside it (0 where none is set): the bill cannot know whether whoever holds it
    was here before, so it says what the bonus is for and promises it to nobody, and what the points are
    worth is of both. `times` is how many times the points a dollar the check would earn in a slow time
    the owner set (1 outside one): said on a line of its own under what the check would earn; "that day"
    where the check counts on another day than the one the bill is printed on (`today` false); with what
    the owner calls the date it earns that by (`named`), as `bill_words` says it. `slow` are
    the lines that name the slow times, where the location's bills do (`Points.slow_said`): said last, after
    the asking, since they are about another day; and only where the check would earn.

    `several` is what the check's other checks are of, on a bill of a table that pays on several checks
    ("table", "tab", "order"). Each of those bills is in somebody else's hands and one number earns the
    lot, so they say what the whole of it would earn, ask for a number and say "you" to nobody.

    Words only, like `bill_words`, and the same promise: nothing is earned by them."""
    earns, first = max(earns, 0), max(first, 0)
    if not earns and not first:
        return ()
    what, whom = (f"This {several}", "") if several else ("This check", " you")
    would = f"would {'have earned' if closed else 'earn'}{whom}"
    if earns:
        lines = [f"{what} {would} {_points(earns)}"]
        if first:
            lines.append(f"and {_points(first, more=True)} {FOR_A_FIRST_VISIT}")
        lines.extend(_slow_line(times, closed or not today, named))
    else:
        lines = [f"A first visit {would} {_points(first)}"]
    money = money_of(earns + first, worth)
    if money > ZERO:
        lines.append(f"worth ${money:,.2f} off a later check")
    number = "a phone number" if several else "your phone number"
    lines.append(
        f"Give us {number} {'next time' if closed else 'to earn it' if earns + first == 1 else 'to earn them'}"
    )
    if earns:
        lines.extend(slow)
    return tuple(lines)


def reward_words(*, name: str = "", has: int = 0, dishes: Iterable[tuple[str, int]] = ()) -> tuple[str, ...]:
    """What the guest's bill says about the dishes to be had for points, a line each; nothing where no dish
    can be named.

    `name` is the guest who pays the check, as `bill_words` names them (may be empty); `has` how many
    points they have now, the count `bill_words` says, so the two agree on one bill; `dishes` each dish the
    bill can name and what one of it costs in points, in the order the owner listed them.

    Where their points get a dish: the dishes they get, the dearest first, since that is the best of what
    is theirs, and `REWARDS_SHOWN` at most. Each stands on a line of its own with what it costs, and "or"
    before every one after the first: a guest with points for two is promised one. Where they get none:
    the dish that takes the fewest points, and how many more it takes. One or the other, never both.

    A dish is named whole, as the menu and the rows of the bill name it: a line too long for the paper is
    the printer's to wrap, as any line is.

    Words only, like `bill_words`: no trade is made by them, and nothing is promised that the check's
    screen would refuse."""
    offered = [(" ".join(str(dish).split()), cost) for dish, cost in dishes]
    offered = [(dish, cost) for dish, cost in offered if dish and cost > 0]
    if not offered:
        return ()
    has = max(has, 0)
    theirs = sorted((one for one in offered if one[1] <= has), key=lambda one: -one[1])[:REWARDS_SHOWN]
    if not theirs:
        dish, cost = min(offered, key=lambda one: one[1])
        return (f"Free {dish} with {_points(cost - has, more=has > 0)}",)
    whose = f"{name}'s" if name else "your"
    return (
        f"Free with {whose} points:",
        *(f"{'or ' if at else ''}{dish}, {_points(cost)}" for at, (dish, cost) in enumerate(theirs)),
    )


__all__ = [
    "BACK_DAYS_LEAST",
    "BACK_DAYS_MOST",
    "BACK_DAYS_USUAL",
    "BACK_MOST",
    "CATERING",
    "DAYS_LEAST",
    "DAYS_MOST",
    "FIRST_VISIT_MOST",
    "ONE",
    "SLOW_MOST",
    "TIMES_MOST",
    "DATES_MOST",
    "DATE_NAME_MOST",
    "DATES_AHEAD",
    "BILL_DATES",
    "YEARLY_MOST",
    "YEARLY_BILL_DAYS",
    "Slow",
    "slow_of",
    "date_of",
    "dates_of",
    "date_words",
    "yearly_date_of",
    "yearly_of",
    "names_held",
    "slow_names_kept",
    "SLOW_NAME_MOST",
    "times_words",
    "GONE",
    "HAND_MOST",
    "HAND_REASON_MAX",
    "KIND",
    "KINDS",
    "NOTHING",
    "OFF",
    "OPEN",
    "OTHER",
    "PER_DOLLAR_MOST",
    "WAITS",
    "WORTH_MOST",
    "Points",
    "REWARDS_MOST",
    "REWARDS_SHOWN",
    "REWARD_POINTS_MOST",
    "Reward",
    "Rule",
    "Seen",
    "Spend",
    "Tally",
    "ask_words",
    "back_due",
    "back_reach",
    "back_visits_of",
    "back_waiting",
    "bill_words",
    "first_visit_of",
    "money_of",
    "points_for",
    "rate_text",
    "reward_words",
    "spent_on",
    "tally",
]
