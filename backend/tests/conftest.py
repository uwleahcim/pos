from __future__ import annotations

import itertools
import os
import re
from typing import Any
from urllib.parse import parse_qs, urlsplit

import pytest
from fastapi.testclient import TestClient

from pos.api.auth import STAFF_SCOPE, STAFF_TTL
from pos.identity import staff as _staff_mod
from pos.menu import service as _menu_service
from pos.menu.defs import Definitions, Localizer
from pos.settings import DEFAULTS, SettingStore
from pos.sync.hlc import HLC
from pos.sync.oplog import Op

from . import answers, both, operations, refusals

# Every answer a test is given is read against what its route declares (tests/answers.py).
answers.watch()
# Every refusal a test is given carries a word the hub lists (tests/refusals.py).
refusals.watch()
# Every operation a test stores is read against what its kind declares (tests/operations.py).
operations.watch()


def pytest_generate_tests(metafunc: pytest.Metafunc) -> None:
    """A module whose store is written twice runs each of its tests on both versions (tests/both.py)."""
    both.generate(metafunc)


# Keep production's 50,000 PBKDF2 rounds verified explicitly (tests/test_staff_api.py), while avoiding ~300 ms
# of repeated PBKDF2 work per `create_app()` + manager sign-in across thousands of tests.
PROD_PIN_HASH_ITERATIONS = _staff_mod.PIN_HASH_ITERATIONS
_staff_mod.PIN_HASH_ITERATIONS = 1

# Built-in menus (`gloriafood`, `restaurant`, `example`) are read from bundled files and never mutated in place:
# parse each once per test process and return a fresh shallow copy of the containers (all entries are frozen).
_orig_load_definitions = _menu_service.load_definitions
_cached_definitions: dict[str, Definitions] = {}
_DICT_ATTRS = (
    "units",
    "allergens",
    "stations",
    "categories",
    "items",
    "variants",
    "groups",
    "words",
    "options",
    "menus",
    "sections",
    "ingredients",
)
_LIST_ATTRS = ("attachments", "entries", "overrides", "recipes")


def _clone_definitions(base: Definitions) -> Definitions:
    loc = Localizer(dict(base.localizer.chains), base.localizer.default)
    out = Definitions(loc)
    for attr in _DICT_ATTRS:
        setattr(out, attr, dict(getattr(base, attr)))
    for attr in _LIST_ATTRS:
        setattr(out, attr, list(getattr(base, attr)))
    return out


def _fast_load_definitions(source: str | None = None) -> Definitions:
    key = source if source is not None else os.environ.get("POS_MENU", "gloriafood")
    if key in ("", "gloriafood", "example", "restaurant"):
        base = _cached_definitions.get(key)
        if base is None:
            base = _orig_load_definitions(key)
            _cached_definitions[key] = base
        return _clone_definitions(base)
    return _orig_load_definitions(source)


_menu_service.load_definitions = _fast_load_definitions


def _install_fastapi_test_caches() -> None:
    """Cache immutable Pydantic TypeAdapters and resolved route signatures across `create_app()` calls in tests.
    Falls back cleanly if a future FastAPI release changes these internals."""
    try:
        import fastapi._compat.v2 as fv2
        import fastapi.dependencies.utils as fdu
        import fastapi.routing as fr
    except Exception:  # noqa: BLE001
        return

    if hasattr(fv2, "ModelField") and hasattr(fv2, "asdict"):
        orig_post_init = fv2.ModelField.__post_init__
        adapter_cache: dict[Any, Any] = {}

        def _cached_post_init(self: Any) -> None:
            fd = fv2.asdict(self.field_info)
            try:
                key = (
                    fd["annotation"],
                    tuple(fd["metadata"]),
                    tuple(sorted(fd["attributes"].items())),
                    tuple(sorted(self.config.items())) if self.config else None,
                )
                hash(key)
            except TypeError:
                orig_post_init(self)
                return
            adapter = adapter_cache.get(key)
            if adapter is None:
                orig_post_init(self)
                adapter_cache[key] = self._type_adapter
            else:
                self._type_adapter = adapter

        fv2.ModelField.__post_init__ = _cached_post_init  # type: ignore[method-assign]

    if hasattr(fdu, "get_typed_signature"):
        orig_sig = fdu.get_typed_signature
        sig_cache: dict[Any, Any] = {}

        def _cached_sig(call: Any) -> Any:
            code = getattr(call, "__code__", None)
            if code is None:
                return orig_sig(call)
            try:
                key = (
                    code,
                    id(getattr(call, "__globals__", None)),
                    getattr(call, "__defaults__", None),
                    tuple(sorted(getattr(call, "__annotations__", {}).items())),
                )
                hash(key)
            except TypeError:
                return orig_sig(call)
            res = sig_cache.get(key)
            if res is None:
                res = orig_sig(call)
                sig_cache[key] = res
            return res

        fdu.get_typed_signature = _cached_sig

    if hasattr(fdu, "get_typed_return_annotation"):
        orig_ret = fdu.get_typed_return_annotation
        ret_cache: dict[Any, Any] = {}

        def _cached_ret(call: Any) -> Any:
            code = getattr(call, "__code__", None)
            if code is None:
                return orig_ret(call)
            try:
                key = (
                    code,
                    id(getattr(call, "__globals__", None)),
                    getattr(call, "__annotations__", {}).get("return"),
                )
                hash(key)
            except TypeError:
                return orig_ret(call)
            if key not in ret_cache:
                ret_cache[key] = orig_ret(call)
            return ret_cache[key]

        fdu.get_typed_return_annotation = _cached_ret
        if hasattr(fr, "get_typed_return_annotation"):
            fr.get_typed_return_annotation = _cached_ret


_install_fastapi_test_caches()

T0 = 1_800_000_000_000
"""The moment most of these tests stand on: Friday, January 15, 2027, 3 AM in Winchester. Real time passes it. What a
test makes that reads a clock is therefore given this one (`PrintService(..., now=lambda: T0 + 1000)`): by the clock
of the machine every slip of it is headed LATE from that day on, and the test fails on a day nobody changed anything."""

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


def server(c, staff_id: str = "s1", name: str = "Amy", role: str = "server") -> dict[str, str]:
    """The header a screen sends once a server signed in on it (the demo server's, signed by the hub behind `c`):
    what a customer's whole card is read with (docs/security.md, "Who may read what"), and what says who did an
    order's operations (tests/test_signed_in.py)."""
    token, _ = c.app.state.tokens.issue(staff_id, name, role, STAFF_TTL, scope=STAFF_SCOPE)
    return {"authorization": f"Bearer {token}"}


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
def declared_operations(request):
    """What a test stores in an order's log is as its kind declares (tests/operations.py). A test marked
    `any_operation` stores what it likes: one about a log that holds what nobody writes."""
    operations.begin(anything=request.node.get_closest_marker(operations.MARK) is not None)


@pytest.hookimpl(hookwrapper=True)
def pytest_runtest_makereport(item, call):
    """A test that stored an operation its kind does not declare fails, even where a route between it and the
    log took the failure for its own and answered 500 (tests/operations.py, `tell`)."""
    outcome = yield
    if call.when == "call":
        operations.tell(outcome.get_result())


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
