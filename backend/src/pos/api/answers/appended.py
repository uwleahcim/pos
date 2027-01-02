"""`POST /orders/{order_id}/ops`: what the hub says of a batch of operations it was sent."""

from __future__ import annotations

from typing import NotRequired, TypedDict


class RefusalProblem(TypedDict):
    """One thing wrong with an operation, in words for the person at the screen."""

    code: str
    message: str
    # of a dish the menu will not sell this way: the choice that is wrong, where it is one choice
    group_id: NotRequired[str | None]
    option_id: NotRequired[str | None]
    component_id: NotRequired[str | None]


class RefusedOp(TypedDict):
    """An operation the hub read and did not take: the screen sets it aside and says why."""

    op_id: str
    error: str  # invalid_line, invalid_payment, invalid_adjustment, none_left, ...
    problems: NotRequired[list[RefusalProblem]]
    message: NotRequired[str]
    # of a check opened at a table that has one (`table_taken`): the check the table has, to open in its place
    order_id: NotRequired[str]


class SentText(TypedDict):
    """A text the batch sent a customer (docs/texts.md)."""

    to: str
    body: str
    locale: str
    order_id: str
    kind: str  # ready | delayed | out | ...


class ReopenedCheck(TypedDict):
    """A closed check the hub opened again by itself because of this batch (`pos.orders.closed`): the screen
    says so, and reads the check again."""

    order_id: str
    op_id: str  # the hub's own `reopen`, as the check's history lists it
    after: str  # the operation it came after: one of this batch, or the one a late `close` could not have seen
    message: str


class ShutCheck(TypedDict):
    """A check that was closed on an earlier day and stays closed, with something new on it because of this
    batch (`pos.orders.closed`, `over`): the screen says so."""

    order_id: str
    after: str  # the operation of this batch that put it there
    message: str


class Appended(TypedDict):
    """What became of a batch: the operations that are new to the log (`accepted`; one sent twice is in the
    log and not in this list), the ones refused, and what the new ones set off."""

    accepted: list[str]
    cursor: int
    print_jobs: list[str]
    texts: list[SentText]
    refused: list[RefusedOp]
    # there only when the batch left a closed check open again: something landed on it that is owed or cooked
    reopened: NotRequired[list[ReopenedCheck]]
    # there only when something landed on a check that was closed on an earlier day
    stays_closed: NotRequired[list[ShutCheck]]


__all__ = ["Appended"]
