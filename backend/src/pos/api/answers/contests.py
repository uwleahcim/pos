"""The staff's contests (`pos.api.contests`, docs/contests.md): the ones on a person's screen, and one with
its whole board."""

from __future__ import annotations

from typing import TypedDict

from . import Money


class ContestRow(TypedDict):
    staff_id: str
    name: str
    role: str
    count: int
    amount: Money
    place: int | None  # null while nothing of theirs counts


class ContestAbout(TypedDict):
    """A contest as a screen is told it: what is kept of it, what it counts as the menu calls that today,
    and where it stands in time."""

    id: str
    name: str
    note: str
    counts: str  # sales | dish | category
    item: str | None
    category: str | None
    what: str  # "" for a contest on sales
    first: str
    last: str
    roles: list[str]
    board: str  # own | all
    set_by: str
    set_ms: int
    state: str  # coming | running | over
    shown: bool
    days: int


class MyContest(ContestAbout):
    """A contest as the person signed in may see it: their own row, how many take part, who is in front,
    and every row only where the contest shows everybody the whole board."""

    takes_part: bool
    me: ContestRow | None
    of: int
    front: list[str]
    standings: list[ContestRow] | None


class MyContests(TypedDict):
    """`GET /contests`."""

    contests: list[MyContest]
    today: str
    now_ms: int


class ContestSum(TypedDict):
    count: int
    amount: Money


class ContestBoard(ContestAbout):
    """`GET /reports/contests/{contest_id}`."""

    standings: list[ContestRow]
    total: ContestSum
    others: ContestSum
    front: list[str]
    of: int
    today: str
    now_ms: int


__all__ = ["ContestAbout", "ContestBoard", "MyContests"]
