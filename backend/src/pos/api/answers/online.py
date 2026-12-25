"""The orders from the website (`pos.api.online`, docs/online-orders.md): how they are doing, a round of
asking out of turn, a push, and one order as the service sent it.

How they are doing says nothing of a customer and no key. The keys and the way in are
`pos.api.answers.keys`."""

from __future__ import annotations

from typing import Any, NotRequired, TypedDict


class OnlineFailure(TypedDict):
    at_ms: int
    reason: str  # in a few words: "GloriaFood did not answer in time"


class OnlineAccountNow(TypedDict):
    """One of the restaurant's accounts by itself."""

    id: str
    name: str  # "" where the restaurant gave none
    test: bool  # the one the restaurant only tests with
    configured: bool  # the hub has its key, and asks it
    asked_ms: int | None
    answered_ms: int | None
    last_failure: OnlineFailure | None
    came: int  # how many of today's orders it brought


class PushRefused(TypedDict):
    """The last push that was turned away, and how many were."""

    at_ms: int
    reason: str
    count: int


class PushTunnel(TypedDict):
    """The tunnel that brings pushes in, as its own program says it stands."""

    there: bool
    state: str  # off | starting | connected | failing | ...
    since_ms: int | None
    reason: str | None  # only while it is failing


class OnlinePushes(TypedDict):
    configured: bool  # the hub takes pushes
    pushed_ms: int | None  # when the last one came
    refused: PushRefused | None
    tunnel: PushTunnel


class OnlineToday(TypedDict):
    """Today's orders by how they came and by what became of them. `unread`: what came and was no order
    the hub could read."""

    came: int
    by_push: int
    by_poll: int
    placed: int
    booked: int
    kept: int
    failed: int
    unread: int


class _Arrival(TypedDict):
    """An order as the hub says it to whoever asks how the online orders are doing: nothing of the
    customer (`pos.online.inbox.Arrival.about`)."""

    source: str  # gloriafood
    id: str  # the service's own number for the order
    kind: str  # pickup | delivery | table_reservation | ..., as the service called it; unreadable
    state: str  # new | placed | booked | kept | failed
    order_id: str | None  # the POS order it became
    said: str  # why it was kept or failed, or what a person should know of one that was placed
    tries: int
    fetched_ms: int
    settled_ms: int | None
    via: str  # poll | push
    account: str  # which of the restaurant's accounts brought it; "" where that is not known
    store: NotRequired[str]  # the account's name, where the restaurant gave one


class OnlineToLookAt(_Arrival):
    """One to look at: since when it is as it is, and whether that is after somebody last looked."""

    test: NotRequired[bool]  # true, and there only then: it came by the account for testing
    at_ms: int
    new: bool


class OnlineTrouble(TypedDict):
    """Something wrong with the online orders right now (`pos.online.service.OnlineOrders._trouble`).
    `account`, `store` and `test` say which account, where there are several; `count` how many pushes
    were turned away."""

    code: str  # not_answering | pushes_refused
    since_ms: int
    reason: str
    urgent: bool
    account: NotRequired[str]
    store: NotRequired[str]
    test: NotRequired[bool]
    count: NotRequired[int]


class OnlineStatus(TypedDict):
    """`GET /online/status` and `POST /online/seen`: how the online orders are doing. The first five say of
    all the accounts together what `accounts` says of each."""

    configured: bool  # the hub asks the service
    source: str | None
    running: bool
    writable: bool
    asked_ms: int | None
    answered_ms: int | None
    last_failure: OnlineFailure | None  # the newest, of an account that is failing now
    accounts: list[OnlineAccountNow]
    push: OnlinePushes
    today: OnlineToday
    waiting: int  # still to be put on the POS
    look: list[OnlineToLookAt]
    seen_ms: int  # when somebody last looked; 0 before anybody did
    news: int  # how many of `look` are new
    trouble: list[OnlineTrouble]


class OnlineAccountAsked(TypedDict):
    """How one account answered a round."""

    id: str
    name: str
    answered: bool
    reason: NotRequired[str | None]
    came: NotRequired[int]


class OnlineAsked(TypedDict):
    """`POST /online/fetch`: a round out of turn. `soon`: the service was asked a moment ago, or is being
    asked right now, so it was left alone and nothing was done. `accounts` is there where the hub asks
    several."""

    asked: bool
    came: int
    known: int
    placed: int
    booked: int
    kept: int
    failed: int
    answered: bool
    reason: str | None  # why the service did not answer
    soon: bool
    accounts: NotRequired[list[OnlineAccountAsked]]
    status: OnlineStatus


class OnlinePushTaken(TypedDict):
    """`POST /online/push`: how many orders the push carried."""

    received: int


class OnlineOrderKept(_Arrival):
    """`GET /online/orders/{ext_id}`: the order with what became of it, and `order` as the service sent it,
    its keys and the customer's own details hidden. What the service sends is its own to change, so it is
    declared as anything."""

    order: dict[str, Any]
