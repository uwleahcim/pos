from __future__ import annotations

import itertools
import os
import re
from urllib.parse import parse_qs, urlsplit

import pytest
from fastapi.testclient import TestClient

from pos.settings import DEFAULTS, SettingStore
from pos.sync.hlc import HLC
from pos.sync.oplog import Op

T0 = 1_800_000_000_000

os.environ.setdefault("POS_DEMO", "1")
"""The suite's hubs are demos: Amy 1111, Ben 2222, Mike 9999 and Holly 3333 sign in on the ones that name no
staff, as the guide says. A hub as it is installed takes none of those PINs (tests/identity/test_demo_pins.py)."""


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


def _named(client, url: str, sent: dict):
    """Who a call a test makes is made in the name of, as the staff of the hub behind `client` has them: by the
    `staff_id` it carries (in its address or its body), else by the name it gives as `by`. None for a call
    that names nobody on the staff."""
    staff = getattr(getattr(client.app, "state", None), "staff", None)
    if staff is None:
        return None
    query = parse_qs(urlsplit(str(url)).query)
    body, params = sent.get("json"), sent.get("params")
    said = [where for where in (body, params) if isinstance(where, dict)]
    ids = [where.get("staff_id") for where in said] + query.get("staff_id", [])
    mine = re.fullmatch(r"/staff/([^/]+)/preferences", urlsplit(str(url)).path)
    if mine:
        ids.append(mine.group(1))
    for staff_id in ids:
        if isinstance(staff_id, str) and staff.get(staff_id) is not None:
            return staff.get(staff_id)
    names = [by.strip() for by in (where.get("by") for where in said) if isinstance(by, str)]
    return next((person for person in staff.all() if person.name in names), None)


@pytest.fixture(autouse=True)
def signed_in_screens(request, monkeypatch):
    """The tests' calls come from screens somebody signed in on, as the app's do: a call made in a person's
    name (`staff_id`, or the name in `by`) carries that person's sign-in, unless the test sends an
    `Authorization` of its own. So the suite runs against the hub as it is installed, which takes the person
    from the token (`pos.api.auth.acting`), and a test goes on saying who acts the way a screen does.

    A test marked `as_sent` gets none of this: its calls go out as written (tests/test_signed_in.py)."""
    if request.node.get_closest_marker("as_sent"):
        return
    send = TestClient.request

    def signed(self, method, url, **sent):
        given = {**dict(self.headers), **dict(sent.get("headers") or {})}
        if not any(name.lower() == "authorization" for name in given):
            person = _named(self, url, sent)
            if person is not None:
                token, _ = self.app.state.tokens.issue(person.staff_id, person.name, person.role, scope="staff")
                sent["headers"] = {**dict(sent.get("headers") or {}), "authorization": f"Bearer {token}"}
        return send(self, method, url, **sent)

    monkeypatch.setattr(TestClient, "request", signed)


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
