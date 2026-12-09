"""A guest's points, counted: a part of `pos.orders.points`, which says how they are counted.

Nothing is kept for a guest's points. `tally` reads them off the guest's checks each time: what the closed
ones earned by the rules in force on their day, the bonus for a first visit and for coming back
(`first_visit_of`, `back_visits_of`, `first_due`, `back_due`), the points given or taken by hand, less what
was spent, the oldest first. `Tally` is the count it comes to.

It counts by the rules as the location holds them (`held.Points`).
"""

from __future__ import annotations

from collections.abc import Iterable, Sequence
from dataclasses import dataclass
from datetime import date, timedelta
from typing import Any

from .held import Points
from .rules import BACK_DAYS_MOST, DAYS_MOST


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
