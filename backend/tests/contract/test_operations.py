"""What an operation carries, written down and held (docs/operations.md).

Each kind of operation declares what its `data` carries (`pos/api/operations.py`), and every operation a
test of the hub stores is read against that (`tests/operations.py`, on from `tests/conftest.py`). Here is
what holds the arrangement itself:

- every kind declares, and nothing is declared of a kind there is not;
- a field of the order or of a dish that the replay keeps is a field the declarations name;
- the reading finds what it is there to find, in both logs, and leaves alone what it is not about;
- every kind is stored here through the hub, by two tables with an evening behind them, so no declaration
  is one that no test happens to read;
- what a manager approved is stored with who approved it, never with the token the PIN gave;
- the app has the declarations in a file of its own (`apps/pos_app/test/operations.json`), written from
  here. The app's pretend hub reads every operation the app's tests send it against that file
  (`apps/pos_app/test/operations.dart`), so a declaration that changes changes a file in the app, and the
  app's tests run and say whether the app still writes what is declared.
"""

from __future__ import annotations

import json
import os
from typing import Any, Required, get_origin, get_type_hints

import pytest
from fastapi.testclient import TestClient
from pydantic import TypeAdapter

from pos.api.operations import DECLARED, SENT, AddLine, Approved, Create, Said, SetField, SetLine
from pos.sync import oplog
from pos.sync.hlc import HLC
from pos.sync.oplog import KINDS, LINE_FIELDS, ORDER_FIELDS, Op, OpStore, replay

from .. import operations
from ..conftest import T0, make_op, managers_pin
from ..hub.rig import REPO
from ..operations import READ, wrong
from ..orders.test_adjustments import payload
from ..orders.test_menu_orders import GTC_QUART, client
from .test_answers import without_words

DSN = os.environ.get("POS_TEST_DATABASE_URL")
NOW = T0 + 100_000  # the logs' clock: after every stamp below


@pytest.fixture(params=["memory", "postgres"])
def log(request):
    """The order log, the one in memory and the one in PostgreSQL."""
    if request.param == "memory":
        yield OpStore(physical=lambda: NOW)
        return
    if not DSN:
        pytest.skip("set POS_TEST_DATABASE_URL to run against PostgreSQL")
    import psycopg

    from pos.sync.pgstore import PgOpStore

    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, ops_owed, schema_migrations")
    held = PgOpStore(DSN, physical=lambda: NOW)
    yield held
    held.close()


# --- what is declared -------------------------------------------------------------------------------------


def test_every_kind_declares_what_it_carries():
    assert set(DECLARED) == KINDS


def test_the_fields_the_replay_keeps_are_the_fields_declared():
    said, approved = set(Said.__annotations__), set(Approved.__annotations__)
    assert said == {"offline", "by", "by_id"} and approved == {"approved_by"}
    assert set(Create.__annotations__) - said == ORDER_FIELDS
    assert set(SetField.__annotations__) - said - approved == ORDER_FIELDS
    assert set(SetLine.__annotations__) - said - {"line_id"} == LINE_FIELDS
    # a new dish says everything a changed one can, but that it is on hold: a dish is put on hold once rung
    assert LINE_FIELDS - set(AddLine.__annotations__) == {oplog.ON_HOLD}


def test_what_a_screen_sends_is_what_the_log_holds_but_for_three_things_said_in_its_own_words():
    assert set(SENT) == KINDS

    def keys(declared: Any) -> dict[str, Any]:
        return TypeAdapter(declared).json_schema().get("properties", {})

    more, other = {}, {}
    for kind in KINDS:
        sent, kept = keys(SENT[kind]), keys(DECLARED[kind])
        assert kept.keys() <= sent.keys(), kind  # a screen may say anything the log holds
        more[kind] = sent.keys() - kept.keys()
        other[kind] = {key for key in kept if sent[key] != kept[key]}
    # the token a manager's PIN gave, with every kind a server may not do alone
    approved = {"set_field", "void_line", "close", "reopen", "void_order", "discount", "charge", "remove_charge"}
    assert all(more[kind] == {"approval"} for kind in approved - {"close"})
    # and what a screen showed as owed when Close was tapped: read by the hub, kept by no log
    assert more["close"] == {"approval", "nothing_due"}
    # what a screen's map showed of the table a tap opened a check at: read by the hub, kept by no log
    assert more["create"] == {"free"} and {kind for kind in KINDS if more[kind]} == approved | {"create"}
    assert {kind for kind in KINDS if "approved_by" in keys(DECLARED[kind])} == approved
    # and two fields of the order: the fee a screen picks, the exemption it asks for
    fields = {"delivery_fee", "tax_exempt"}
    assert {kind: other[kind] for kind in KINDS if other[kind]} == {"create": fields, "set_field": fields}

    # and one key a screen may leave to the hub: the name of the dish it rings in, which the menu says
    def needed(declared: Any) -> set[str]:
        return set(TypeAdapter(declared).json_schema().get("required", []))

    left = {kind: needed(DECLARED[kind]) - needed(SENT[kind]) for kind in KINDS}
    assert {kind: keys for kind, keys in left.items() if keys} == {"add_line": {"item"}}
    assert all(needed(SENT[kind]) <= needed(DECLARED[kind]) for kind in KINDS)

    picked = make_op("set_field", delivery_fee={"up_to": "3", "measured": {"miles": "2.4", "minutes": 9}})
    typed = make_op("create", delivery_fee={"custom": "15.00"})
    asked = make_op("set_field", tax_exempt={"organisation": "Winchester PTA", "certificate": "E-1"}, approval="tok")
    for op in (picked, typed, asked):
        assert wrong(op, sent=True) == [] and wrong(op) != [], op  # a screen's word, and no word of the log's
    kept = make_op("set_field", delivery_fee={"by": "miles", "up_to": "3", "amount": "4.00", "taxed": False})
    assert wrong(kept) == [] and wrong(kept, sent=True) != []  # the hub's word, which no screen says


def always(kind: str) -> set[str]:
    """The keys an operation of `kind` always carries: the ones its declaration marks `Required`."""
    hints = get_type_hints(DECLARED[kind], include_extras=True)
    return {key for key, hint in hints.items() if get_origin(hint) is Required}


def test_with_the_keys_it_always_has_and_no_other_every_kind_is_one_the_replay_reads():
    """So a key the replay comes to count on is one the declaration says is always there."""
    whole = {
        "line_id": "L1",
        "item": "Tea",
        "to": {"order_id": "o2", "line_id": "M1"},
        "discount_id": "D1",
        "charge_id": "C1",
        "payment_id": "P1",
    }
    assert {key for kind in KINDS for key in always(kind)} == whole.keys()
    for kind in sorted(KINDS):
        bare = make_op(kind, at=1, **{key: whole[key] for key in always(kind)})
        assert wrong(bare) == []
        assert replay([make_op("create", table="12"), bare], "o1") is not None, kind


# --- the reading ------------------------------------------------------------------------------------------

TEA = {"line_id": "L1", "item": "Tea", "priced": {"name": "Tea", "unit_price": "2.00"}}


def refused(log: Any, kind: str, data: dict[str, Any]) -> str:
    """What the reading said of an operation as `log` stored it: the words it failed the test with, and ""
    when it let the operation through."""
    try:
        log.append([make_op(kind, **data)])
    except AssertionError as failed:
        # what it said is kept until the test ends, for the test that never saw it raised: taken off here
        assert operations.left() == [str(failed)]
        return str(failed)
    return ""


def test_an_operation_that_fits_its_declaration_is_stored_and_no_more_is_said(log):
    before = dict(READ)
    assert refused(log, "create", {"table": "12", "guests": 2, "by": "Amy", "by_id": None}) == ""
    assert refused(log, "add_line", {**TEA, "qty": 2, "seat": None, "offline": True}) == ""
    # a key that is not always there may be left out, down to the one the replay cannot do without
    assert refused(log, "set_line", {"line_id": "L1"}) == ""
    assert refused(log, "close", {}) == ""
    assert {kind: READ[kind] - before.get(kind, 0) for kind in ("create", "add_line", "set_line", "close")} == {
        "create": 1,
        "add_line": 1,
        "set_line": 1,
        "close": 1,
    }
    assert [op.kind for op in log.for_order("o1")] == ["create", "add_line", "set_line", "close"]


@pytest.mark.parametrize(
    ("kind", "data", "said"),
    [
        ("create", {"colour": "red"}, "colour"),  # a key the declaration does not name
        ("add_line", {**TEA, "request": {"variant_id": "TEA:pot", "hot": True}}, "request.hot"),  # at any depth
        ("move_line", {"line_id": "L1"}, "to"),  # a key that is always there, and is not
        ("set_line", {"line_id": "L1", "qty": "2"}, "qty"),  # a string where a number is declared
        ("pay", {"payment_id": "P1", "amount": 10}, "amount"),  # and a number where a string is
        ("void_line", {"line_id": None}, "line_id"),  # null where it is not allowed
        ("done", {"station": "wok", "line_ids": "L1"}, "line_ids"),  # one where a list of them is declared
        ("reopen", {"approval": "a-token"}, "approval"),  # what a screen sends and no log holds
        ("set_field", {"delivery_fee": {"up_to": "3"}}, "delivery_fee.amount"),  # a fee picked, not yet priced
    ],
)
def test_one_that_does_not_fit_fails_the_test_that_stored_it(log, kind: str, data: dict[str, Any], said: str):
    words = refused(log, kind, data)
    assert "an operation was stored that its kind does not declare (pos/api/operations.py)" in words
    assert f"\n  {kind} " in words and f": {said}: " in words, words
    assert f"`{operations.MARK}`" in words  # and what to do, if the operation is as it is meant
    assert [op.kind for op in log.for_order("o1")] == [kind]  # the log itself took it, as a hub in service does


def test_an_operation_the_log_has_already_is_not_read_again(log):
    op = make_op("create", table="12")
    before = READ.get("create", 0)
    assert log.append([op]) == [op] and log.append([op]) == []
    assert READ["create"] == before + 1


@pytest.mark.any_operation
def test_a_test_that_says_so_stores_what_it_likes(log):
    before = dict(READ)
    assert refused(log, "create", {"colour": "red"}) == ""
    assert refused(log, "set_line", {"line_id": 7, "qty": "many"}) == ""
    assert READ == before


def test_every_problem_is_said_with_where_it_is_and_what_is_there():
    assert wrong(make_op("add_line", **TEA)) == []
    problems = wrong(make_op("discount", discount_id="D1", value=10, approval="a-token", line_id=None, note=["x"]))
    assert sorted(line.split(":")[0] for line in problems) == ["approval", "note", "value"]
    assert any(line.endswith("(it is '10')") for line in problems)
    assert any("only a screen sends it" in line for line in problems)
    assert [line.split(":")[0] for line in wrong(make_op("pay", amount="10.00"))] == ["payment_id"]


def test_what_is_declared_is_the_version_the_hub_writes_now(monkeypatch):
    odd = make_op("create", colour="red")
    assert wrong(odd) != []
    # once there is a version 2, an operation of version 1 is one a hub reads through an upgrade
    # (docs/op-versions.md): what is declared is the shape it has after, not the one it is stored in
    monkeypatch.setattr(oplog, "OP_VERSION", 2)
    assert wrong(odd) == []


def test_a_failure_the_hub_took_for_its_own_fails_the_test_all_the_same():
    """A route answers 500 whatever went wrong under it, and a test may not look at what it was answered."""

    def ran(outcome: str, longrepr: Any = None) -> pytest.TestReport:
        return pytest.TestReport("tests/t.py::t", ("tests/t.py", 0, "t"), {}, outcome, longrepr, "call")  # type: ignore[arg-type]

    log = OpStore(physical=lambda: NOW)
    passed = ran("passed")
    operations.tell(passed)
    assert passed.passed  # nothing was stored that should not be: nothing is said

    def swallowed() -> str:
        with pytest.raises(AssertionError) as failed:
            log.append([make_op("create", colour="red")])
        return str(failed.value)

    words = swallowed()
    operations.tell(passed)
    assert passed.failed and passed.longrepr == words
    assert operations.left() == []  # said once

    # a test that failed over what came of it keeps its own failure, and is told why beside it
    words = swallowed()
    failed_later = ran("failed", "assert 500 == 202")
    operations.tell(failed_later)
    assert failed_later.longrepr == "assert 500 == 202" and failed_later.sections == [("operations stored", words)]

    # and one that failed at the line that stored it has said it already
    words = swallowed()
    at_the_line = ran("failed", words)
    operations.tell(at_the_line)
    assert at_the_line.sections == [] and operations.left() == []


# --- every kind, stored here ------------------------------------------------------------------------------


def send(c: TestClient, order_id: str, *ops: dict[str, Any]) -> None:
    for op in ops:  # each as a screen sends it
        as_sent = Op(op["op_id"], order_id, HLC.parse(op["hlc"]), op["device"], op["kind"], op["data"])
        assert wrong(as_sent, sent=True) == [], op
    answer = c.post(f"/orders/{order_id}/ops", json=list(ops))
    assert answer.status_code == 202 and answer.json()["refused"] == [], answer.text


def an_evening() -> TestClient:
    """Two tables and all that a screen can do to a check, each kind of operation once at least: table 12
    orders for two, tells of an allergy, holds a dish, sends the rest, gets a discount and a gratuity, splits
    the check and pays some of it; a dish rung in wrong is voided with a manager's PIN and one goes to table
    14; the check is closed with money still owed, opened again and voided whole. The hub they did it at."""
    c = client()
    amy = {"by": "Amy", "by_id": "s1"}

    def pin() -> dict[str, str]:
        return managers_pin(c)

    send(c, "o2", payload("z", "create", 0, "o2", table="14", guests=2, server="Amy", order_type="dine_in"))
    send(
        c,
        "o1",
        payload("a", "create", 1, table="12", guests=2, server="Amy", server_id="s1", order_type="dine_in"),
        payload("b", "add_line", 2, line_id="L1", item="?", qty=1, seat=1, course="1", request=GTC_QUART, **amy),
        payload("c", "add_line", 3, line_id="L2", item="?", qty=2, seat=2, request={"variant_id": "TSINGTAO:bottle"}),
        payload("d", "add_line", 4, line_id="L3", item="?", qty=1, request={"variant_id": "CALROLL:roll"}, **amy),
        payload("e", "allergy", 5, seat=1, allergens=["peanut"], note="carries a pen", **amy),
        payload("f", "set_line", 6, line_id="L2", qty=3, note="cold", on_hold=True, **amy),
        payload("g", "fire", 7, course="*", **amy),
        payload("h", "done", 8, station="wok", line_ids=["L1"], done=True),
        payload("i", "discount", 9, discount_id="D1", reason="loyalty", kind="percent", value="10", applied_by="Amy"),
        payload("j", "remove_discount", 10, discount_id="D1", **amy),
        payload("k", "charge", 11, charge_id="C1", code="auto_gratuity", applied_by="Amy", **amy),
        payload("l", "charge", 12, charge_id="C2", code="auto_gratuity", applied_by="Amy", **amy),
        payload("m", "remove_charge", 13, charge_id="C2", **amy),
        payload("n", "set_field", 14, split={"by": "seat"}, note="by the window", **amy),
        payload("o", "pay", 15, payment_id="P1", method="cash", amount="10.00", tendered="20.00", check=1, **amy),
    )
    send(c, "o1", payload("p", "void_line", 16, line_id="L3", reason="rung-in-wrong", **amy, **pin()))
    came = {"from": {"order_id": "o1", "line_id": "L1"}}
    send(c, "o2", payload("q", "add_line", 17, "o2", line_id="M1", item="?", **came, **amy))
    send(c, "o1", payload("r", "move_line", 18, line_id="L1", to={"order_id": "o2", "line_id": "M1"}, **amy))
    send(c, "o1", payload("s", "close", 19, reason="left", **amy, **pin()))
    send(c, "o1", payload("t", "reopen", 20, **amy, **pin()))
    send(c, "o1", payload("u", "void_order", 21, reason="rung-in-wrong", **amy, **pin()))
    return c


def test_every_kind_is_stored_here_as_the_hub_stores_it():
    before = dict(READ)
    c = an_evening()
    assert {kind for kind in KINDS if READ.get(kind, 0) > before.get(kind, 0)} == KINDS
    # the hub's own hand is in what was read: the dish as the menu priced it, the dish that came with where
    # from and when the kitchen got it, the rule of the charge, the name of the reason
    stored = {op.op_id: op.data for order_id in ("o1", "o2") for op in c.app.state.store.for_order(order_id)}
    assert stored["b"]["priced"]["unit_price"] and stored["b"]["item"] == stored["b"]["priced"]["name"]
    assert stored["q"]["from"] == {"order_id": "o1", "line_id": "L1", "table": "12"} and stored["q"]["sent"]
    assert stored["q"]["done"].keys() == {"wok"} and stored["q"]["priced"] == stored["b"]["priced"]
    assert stored["k"]["name"].startswith("Gratuity 18%") and stored["k"]["gratuity"] is True
    assert stored["p"]["reason_name"] and stored["p"]["sent"] is True
    assert stored["s"]["reason_name"] and float(stored["s"]["owed"]) > 0


def test_what_a_manager_approved_is_stored_with_who_and_never_with_the_token():
    c = an_evening()
    stored = {op.op_id: op for order_id in ("o1", "o2") for op in c.app.state.store.for_order(order_id)}
    # the void of a sent dish, the check closed with money owed, opened again, and voided whole
    for op_id in ("p", "s", "t", "u"):
        data = stored[op_id].data
        assert data["approved_by"] == {"staff_id": "s3", "name": "Mike"}, stored[op_id]
    assert not any("approval" in op.data for op in stored.values())


# --- the declarations, for the app ------------------------------------------------------------------------

FOR_THE_APP = REPO / "apps" / "pos_app" / "test" / "operations.json"


def for_the_app() -> dict[str, Any]:
    """What the app's tests are given: for each kind the name of its type as a screen sends it (`SENT`), and
    every type such an operation is made of, written out as `answers.json` writes the answers (JSON Schema,
    less the words for people)."""
    kinds: dict[str, str] = {}
    schemas: dict[str, Any] = {}
    for kind in sorted(SENT):
        schema = TypeAdapter(SENT[kind]).json_schema(ref_template="#/schemas/{model}")
        made_of = {**schema.pop("$defs", {}), SENT[kind].__name__: schema}
        for name, one in made_of.items():
            assert schemas.setdefault(name, one) == one, f"two types are called {name}"
        kinds[kind] = SENT[kind].__name__
    return {"kinds": kinds, "schemas": {name: without_words(schemas[name]) for name in sorted(schemas)}}


def test_the_app_has_the_operations_as_they_are_declared():
    now = json.dumps(for_the_app(), indent=1, sort_keys=True, ensure_ascii=True) + "\n"
    if os.environ.get("POS_ROUTES_WRITE"):
        FOR_THE_APP.write_text(now, encoding="utf-8")
    assert FOR_THE_APP.exists() and FOR_THE_APP.read_text(encoding="utf-8") == now, (
        "apps/pos_app/test/operations.json is not what the hub declares an operation carries. "
        "POS_ROUTES_WRITE=1 pytest tests/contract/test_operations.py writes it; then run the app's tests, "
        "which say whether the app still writes what is declared."
    )


def test_the_apps_file_names_every_kind_and_all_it_is_made_of():
    written = for_the_app()
    assert written["kinds"].keys() == KINDS
    schemas = written["schemas"]

    def named(node: Any) -> set[str]:
        if isinstance(node, dict):
            here = {node["$ref"].rsplit("/", 1)[1]} if isinstance(node.get("$ref"), str) else set()
            return here.union(*(named(value) for value in node.values()))
        return set().union(*(named(value) for value in node)) if isinstance(node, list) else set()

    assert named(schemas) | set(written["kinds"].values()) == schemas.keys()  # nothing missing, nothing spare
    # the keys a kind always has are said, and what may be null says so
    assert schemas["AddLineSent"]["required"] == ["line_id"] and "required" not in schemas["Fire"]
    assert schemas["SetLine"]["properties"]["seat"] == {"anyOf": [{"type": "integer"}, {"type": "null"}]}
    # a dish's choices and an order's fields are the types the answers have, under the same names
    assert {"DishRequest", "CheckSplit", "PricedKept", "Approver"} <= schemas.keys()
    # as a screen sends them: the fee it picks and the exemption it asks for, not the hub's word for either
    assert {"FeePicked", "ExemptAsked"} <= schemas.keys() and not {"DeliveryFee", "OrderTaxExempt"} & schemas.keys()
    assert "approval" in schemas["VoidLineSent"]["properties"]
