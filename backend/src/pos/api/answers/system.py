"""What the hub says of itself (`pos.api.system`): that it is up, the texts it sent, and for a manager
looking into a fault the log as it was written (`GET /ops`)."""

from __future__ import annotations

from typing import Any, NotRequired, TypedDict

from .appended import SentText


class Health(TypedDict):
    status: str
    cursor: int
    role: str  # primary | replica | memory
    node: str
    screens: int  # the terminals holding the change feed open on this process
    schema: NotRequired[int]  # the newest migration, where there is a database


class TextsSent(TypedDict):
    messages: list[SentText]
    provider: str


class LoggedOp(TypedDict):
    """An operation as the log holds it. `data` is whatever its kind wrote, and in a log from before the
    door whatever a screen sent (docs/operations.md): nothing here reads it."""

    op_id: str
    order_id: str
    hlc: str
    device: str
    kind: str
    data: dict[str, Any]
    v: int


class OpsSince(TypedDict):
    ops: list[LoggedOp]
    cursor: int


__all__ = ["Health", "OpsSince", "TextsSent"]
