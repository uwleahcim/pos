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
and last as long as a check's; points taken come off like points spent, the oldest first. How much one change
may be and how long its reason are the list's own limits (`HAND_MOST`, `HAND_REASON_MAX`), handed on from
here as before: the points are built on the list of changes, and the list knows of no order.

Where each part lives, all of it to be had from here as before (it was one file of 1,916 lines until the
audit of 2026-12-08, "Files that do several jobs"):

- `rules`: the limits, and each rule as it is kept and read: a version of the rules, a time or a date that
  earns more, what points are worth and what they buy.
- `held`: `Points`, the whole setting as the location holds it, and what a manager's save makes of it.
- `tally`: a guest's points counted off their checks, with the bonus for a first visit and for coming back.
- `words`: what a bill says of all of it.

A part imports only from the parts above it in this list (tests/orders/test_points_parts.py).
"""

from __future__ import annotations

from ...point_changes import HAND_MOST, HAND_REASON_MAX
from .held import Points
from .rules import (
    BACK_DAYS_LEAST,
    BACK_DAYS_MOST,
    BACK_DAYS_USUAL,
    BACK_MOST,
    BILL_DATES,
    BILL_LINE,
    CATERING,
    DATE_NAME_MOST,
    DATES_AHEAD,
    DATES_MOST,
    DAYS_LEAST,
    DAYS_MOST,
    FIRST_VISIT_MOST,
    GONE,
    KIND,
    KINDS,
    NOTHING,
    OFF,
    ONE,
    OPEN,
    OTHER,
    PER_DOLLAR_MOST,
    REWARD_POINTS_MOST,
    REWARDS_MOST,
    REWARDS_SHOWN,
    SLOW_MOST,
    SLOW_NAME_MOST,
    TIMES_MOST,
    WAITS,
    WORTH_MOST,
    YEARLY_BILL_DAYS,
    YEARLY_MOST,
    Reward,
    Rule,
    Slow,
    Spend,
    clock_words,
    date_of,
    date_words,
    dates_of,
    days_words,
    money_of,
    names_held,
    points_for,
    rate_text,
    slow_names_kept,
    slow_of,
    times_words,
    yearly_date_of,
    yearly_of,
)
from .tally import (
    Seen,
    Tally,
    back_due,
    back_reach,
    back_visits_of,
    back_waiting,
    first_due,
    first_visit_of,
    spent_on,
    tally,
)
from .words import ask_words, bill_words, reward_words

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
    "first_due",
    "BILL_LINE",
    "clock_words",
    "days_words",
]
