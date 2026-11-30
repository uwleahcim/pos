from __future__ import annotations

import itertools

import pytest

from pos.settings import DEFAULTS, SettingStore
from pos.sync.hlc import HLC
from pos.sync.oplog import Op

T0 = 1_800_000_000_000


def make_op(kind: str, order_id: str = "o1", at: int = 0, node: str = "a", **data) -> Op:
    """An op stamped `at` milliseconds after T0 on `node`."""
    return Op(
        op_id=f"{node}-{at}-{next(_seq)}",
        order_id=order_id,
        hlc=HLC(T0 + at, 0, node),
        device=node,
        kind=kind,
        data=data,
    )


_seq = itertools.count()


def servers_void() -> SettingStore:
    """Location settings that let a server void a sent dish with a reason alone: for the tests about what a
    void prints, which have no manager at hand. The default asks for a manager's PIN (tests/orders/test_voids.py)."""
    settings = SettingStore()
    settings.put("voids", {**DEFAULTS["voids"], "approval": "none"})
    return settings


def managers_pin(c, order_id: str = "o1") -> dict[str, str]:
    """What an operation carries once a manager typed the PIN for it at the hub behind `c` (the demo
    manager's): the void of a sent dish or of a whole check, a closed check opened again
    (tests/orders/test_voids.py, test_void_ways_round.py). For the tests about what comes after."""
    body = {"device": "t1", "pin": "9999", "order_id": order_id, "purpose": "void"}
    return {"approval": c.post("/approvals", json=body).json()["approval"]}


def office(c, pin: str = "9999", device: str = "office") -> dict[str, str]:
    """The header of a manager's back-office session at the hub behind `c` (the demo manager's PIN): what the
    report of adjustments, the pictures of a check and the texts that went out are read with
    (tests/test_open_pages.py)."""
    answer = c.post("/admin/session", json={"device": device, "pin": pin})
    assert answer.status_code == 200, answer.text
    return {"authorization": f"Bearer {answer.json()['token']}"}


@pytest.fixture
def op():
    return make_op


def seed(c, *ops: dict) -> None:
    """Operations the hub wrote itself, put straight into the log of the app behind `c` (a TestClient, or the
    app): how an online order's dishes arrive (`pos.online.place`), each with the price it carries. A screen
    cannot say what a dish costs (tests/orders/test_prices.py), so a test that wants a dish at a price of its
    own, with no menu behind it, puts it on the check this way. `ops` are the dicts a test would post."""
    app = getattr(c, "app", c)
    app.state.store.append(
        [
            Op(o["op_id"], o["order_id"], HLC.parse(o["hlc"]), o["device"], o["kind"], dict(o.get("data") or {}))
            for o in ops
        ]
    )


def no_menu(op: dict) -> bool:
    """Whether an operation a test would post is a dish with no menu behind it: a new line that names no
    choices, comes from no other check and takes no dish's place. The hub refuses one from a screen."""
    data = op.get("data") or {}
    plain = not isinstance(data.get("request"), dict) and "from" not in data and "replaces" not in data
    return op.get("kind") == "add_line" and plain


def own_dishes(c, ops) -> list[dict]:
    """A batch a test would post, less its dishes with no menu behind them: those are written into the log as
    the hub's own first (`seed`), and what comes back is what a screen may send. For the many tests that are
    about something else than how a dish is priced, and want tea at ten dollars with no menu to say so; what
    the hub makes of a screen's own dishes is in tests/orders/test_menu_orders.py and test_prices.py."""
    ops = list(ops)
    seed(c, *(op for op in ops if no_menu(op)))
    return [op for op in ops if not no_menu(op)]
