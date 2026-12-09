"""The rules of the points as the location holds them: a part of `pos.orders.points`, which says what the
rules mean.

`Points` is the whole `points` setting read (`of`): every version of the rules, the oldest first, how long
points last, what they are worth when spent, the dishes that can be had for them and what the bill says of
all that. It answers what a check earns and by which version (`on`, `earned`, `made`), the bonus for a
first visit and for coming back (`welcome`, `returned`), says itself for the app (`about`, `setting`) and
makes the next setting of what a manager saves (`saved`), keeping the versions that still reach a check
that counts.

It is built of the values of `rules` and read with that part's readers.
"""

from __future__ import annotations

from collections.abc import Mapping, Sequence
from dataclasses import dataclass
from datetime import date, timedelta
from decimal import ROUND_FLOOR, Decimal
from typing import Any

from ...point_changes import HAND_MOST, HAND_REASON_MAX
from .rules import (
    BACK_DAYS_LEAST,
    BACK_DAYS_MOST,
    BACK_DAYS_USUAL,
    BACK_MOST,
    BILL_DATES,
    CATERING,
    DATE_NAME_MOST,
    DATES_AHEAD,
    DATES_MOST,
    DAYS_LEAST,
    DAYS_MOST,
    EARLIER_SHOWN,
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
    SLOW_MOST,
    SLOW_NAME_MOST,
    TIMES_MOST,
    VERSIONS_KEPT,
    VERSIONS_REACH,
    WAITS,
    WORTH_MOST,
    YEARLY_BILL_DAYS,
    YEARLY_MOST,
    ZERO,
    Reward,
    Rule,
    Spend,
    by_date,
    dates_of,
    names_held,
    rate_text,
    read_away,
    read_bonus,
    read_rate,
    read_rewards,
    read_rule,
    read_spend,
    slow_names_kept,
    slow_of,
    yearly_of,
)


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
            (rule for rule in map(read_rule, held if isinstance(held, list) else ()) if rule is not None),
            key=lambda rule: rule.since,
        )
        days = (setting or {}).get("days")
        if isinstance(days, bool) or not isinstance(days, int) or not DAYS_LEAST <= days <= DAYS_MOST:
            days = DAYS_MOST
        return cls(
            tuple(rules),
            days,
            read_spend((setting or {}).get("spend")),
            (setting or {}).get("on_bill") is True,
            (setting or {}).get("ask_number") is True,
            read_rewards((setting or {}).get("rewards")),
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
        named = dict.fromkeys(slow.lines() for slow in (*slows, *sorted(dates, key=by_date)[:BILL_DATES]))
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
            read = read_rate(data["per_dollar"])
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
            whole = read_bonus(data["first_visit"])
            if whole is None:
                raise ValueError(
                    f"points for a first visit is a whole number from 0 to {FIRST_VISIT_MOST:,}; 0 is none"
                )
            bonus = whole
        back = was.back
        if data.get("back") is not None:
            whole = read_bonus(data["back"], BACK_MOST)
            if whole is None:
                raise ValueError(f"points for coming back is a whole number from 0 to {BACK_MOST:,}; 0 is none")
            back = whole
        away = was.back_days
        if data.get("back_days") is not None:
            whole = read_away(data["back_days"])
            if whole is None:
                raise ValueError(f"days away is a whole number of days, from {BACK_DAYS_LEAST} to {BACK_DAYS_MOST}")
            away = whole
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
            read = read_rate(data["worth"])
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
    counted: Decimal = visit.net - (ZERO if rule.alcohol else visit.alcohol)
    return counted > ZERO


def _pruned(rules: Sequence[Rule], today: date) -> tuple[Rule, ...]:
    """The versions that can still govern a check whose points are read: the one in force
    `VERSIONS_REACH` days ago and every later one, `VERSIONS_KEPT` at most."""
    reach = today - timedelta(days=VERSIONS_REACH)
    first = 0
    for at, rule in enumerate(rules):
        if rule.since <= reach:
            first = at
    return tuple(rules[first:][-VERSIONS_KEPT:])
