"""What a bill says of points: a part of `pos.orders.points`, which says when a bill says them.

What the guest's bill says of the points of the guest who pays (`bill_words`), what the bill of a check
with no guest on it says where the location's bills ask for a number (`ask_words`), and the lines for the
dishes to be had for points (`reward_words`). Words and nothing else: each is handed the figures, and reads
no order and no setting.
"""

from __future__ import annotations

from collections.abc import Iterable, Sequence
from decimal import Decimal

from .rules import BILL_LINE, ONE, REWARDS_SHOWN, ZERO, money_of, times_words

FOR_A_FIRST_VISIT = "for a first visit"
"""What the bill calls the bonus, wherever it says one."""
FOR_COMING_BACK = "for coming back"
"""And what it calls the bonus of a guest who was away."""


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
    also: tuple[str, ...] = (f"and {_points(first, more=True)} {what}",) if first else ()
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
