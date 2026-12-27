"""What the hub does with an operation that is not as its kind declares (docs/operations.md, "At the door").

A screen keeps what it rang in until the hub has it, and a screen that is told 500 sends it again for as
long as it takes, with everything rung in since waiting behind (`apps/pos_app/lib/outbox.dart`). So the
hub keeps the tap and leaves out what it cannot read (Mike, 2026-12-07):

- a detail it cannot read is left out, the rest of the operation goes through, and the hub's log says so;
- an operation that does not say what it is about, in a way that can be read, is refused and the screen
  told in words: a dish with no `line_id`, a `fire` whose course is a list;
- what a rule of the hub judges is still refused by that rule, in its own words;
- and nothing a screen sends is answered with a 500, nor gets into the log in a shape its kind does not
  declare.

`test_every_key_of_every_kind_with_something_odd_under_it` holds all four, on both order logs: each kind of
operation is sent with each of `ODD` under each key it declares, to an order that was waiting for it. The
tests above it say the same of one case each, in words. Every answer and every operation stored is read
against its declaration as in any other test (`tests/answers.py`, `tests/operations.py`), and a route that
raises fails the test that called it.

The last section is about a log that holds such an operation already, written before there was a door: the
replay passes over what it cannot read (`pos.sync.oplog.apply`), so the order still reads. What a screen
is then answered of it is in `test_old_logs.py`.
"""

from __future__ import annotations

import json
import logging
from collections.abc import Iterator
from typing import Any, NotRequired, Required, get_args, get_origin, get_type_hints

import pytest
from fastapi.testclient import TestClient
from pydantic import TypeAdapter, ValidationError

from pos.api import door
from pos.api.app import create_app
from pos.api.operations import DECLARED, SENT
from pos.menu.service import MenuService, load_definitions
from pos.orders.adjustments import default_rules
from pos.orders.check import check_for
from pos.printing.service import PrintService
from pos.sync.hlc import HLC
from pos.sync.oplog import KINDS, NAMED, Op, OpStore, replay
from pos.tax import massachusetts

from ..conftest import T0, managers_pin
from ..orders.test_adjustments import payload
from ..orders.test_menu_orders import DINNER, GTC_QUART
from .test_operations import DSN, NOW

ODD: tuple[Any, ...] = (None, True, 7, 2.5, "x", "", [], ["x"], {}, {"a": 1})
"""What is put under each key: one of every kind of value JSON has, and the empty ones."""
GONE = object()  # and, for a key that is always there, the key not there at all


@pytest.fixture(params=["memory", "postgres"])
def hub(request) -> Iterator[TestClient]:
    """A hub over each order log: the one in memory stores an operation and reads the order after, the one
    in PostgreSQL reads the order as it stores, inside the transaction."""
    if request.param == "memory":
        yield _hub(OpStore(physical=lambda: NOW))
        return
    if not DSN:
        pytest.skip("set POS_TEST_DATABASE_URL to run against PostgreSQL")
    import psycopg

    from pos.sync.pgstore import PgOpStore

    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, ops_owed, schema_migrations")
    held = PgOpStore(DSN, physical=lambda: NOW)
    yield _hub(held)
    held.close()


def _hub(log: Any) -> TestClient:
    menu = MenuService(load_definitions("restaurant"), now=lambda: DINNER)
    return TestClient(create_app(log, menu=menu, taxes=massachusetts(), printing=PrintService([])))


QUART = {"line_id": "L1", "item": "?", "request": GTC_QUART}


def waiting(c: TestClient, kind: str, o: str) -> dict[str, Any]:
    """Makes order `o` at the hub behind `c`, as far as an operation of `kind` needs it, and gives that
    operation's data as a screen sends it: a table of two with one dish, and whatever the operation is
    about (the discount it takes off, the check its dish goes to, the manager's PIN a closed check is opened
    with)."""
    seated = [payload(f"{o}-a", "create", 0, o, table="12", guests=2), payload(f"{o}-b", "add_line", 1, o, **QUART)]
    ahead: dict[str, list[dict[str, Any]]] = {
        "reopen": [payload(f"{o}-c", "close", 2, o)],
        "remove_discount": [
            payload(f"{o}-c", "discount", 2, o, discount_id="D1", reason="loyalty", kind="percent", value="10")
        ],
        "remove_charge": [payload(f"{o}-c", "charge", 2, o, charge_id="C1", code="auto_gratuity")],
        "done": [payload(f"{o}-c", "fire", 2, o, course="*")],
    }
    asked: dict[str, dict[str, Any]] = {
        "create": {"table": "12", "guests": 2},
        "set_field": {"note": "by the window"},
        "add_line": {"line_id": "L2", "item": "?", "request": GTC_QUART, "qty": 1},
        "move_line": {"line_id": "L1", "to": {"order_id": f"{o}-to", "line_id": "M1"}},
        "set_line": {"line_id": "L1", "note": "cold"},
        "void_line": {"line_id": "L1", "reason": "rung-in-wrong"},
        "fire": {"course": "*"},
        "close": {},
        "reopen": {},
        "void_order": {"reason": "rung-in-wrong"},
        "discount": {"discount_id": "D1", "reason": "loyalty", "kind": "percent", "value": "10"},
        "remove_discount": {"discount_id": "D1"},
        "charge": {"charge_id": "C1", "code": "auto_gratuity"},
        "remove_charge": {"charge_id": "C1"},
        "pay": {"payment_id": "P1", "method": "cash", "amount": "1.00"},
        "allergy": {"seat": 1, "allergens": ["peanut"], "note": "carries a pen"},
        "done": {"station": "wok", "line_ids": ["L1"], "done": True},
    }
    if kind != "create":
        went = c.post(f"/orders/{o}/ops", json=seated + ahead.get(kind, []))
        assert went.status_code == 202 and went.json()["refused"] == [], went.text
    if kind == "move_line":
        # The other check has the dish and this one has not let it go: how a log from before 2026-12-28 may hold
        # it. Since then the hub does both in one step, and has nothing to store of a screen's own word for the
        # second (docs/moves.md).
        other, came = f"{o}-to", {"from": {"order_id": o, "line_id": "L1"}}
        tea = {"line_id": "M1", "item": "Tea", "priced": {"name": "Tea", "unit_price": "2.00"}}
        c.app.state.store.append([op(other, 2, "create", table="14"), op(other, 3, "add_line", **tea, **came)])
    return {**asked[kind], **(managers_pin(c, o) if kind == "reopen" else {})}


def send(c: TestClient, kind: str, o: str, data: dict[str, Any]) -> tuple[str, Any]:
    """Sends order `o` one operation and says what became of it: "stored" and its data as the log holds it,
    or the word it was refused with and the problems the screen was told. (A rule may take the
    operation and still tell the screen of one key it did not: the bag of a to-go order. That is stored.)"""
    op_id = f"{o}-x"
    answer = c.post(f"/orders/{o}/ops", json=[payload(op_id, kind, 50, o, **data)])
    assert answer.status_code == 202, answer.text
    body = answer.json()
    held = [op.data for op in c.app.state.store.for_order(o) if op.op_id == op_id]
    assert all(refusal["op_id"] == op_id for refusal in body["refused"])
    if body["accepted"]:
        assert body["accepted"] == [op_id] and len(held) == 1
        return "stored", held[0]
    assert len(body["refused"]) == 1 and held == []
    return body["refused"][0]["error"], body["refused"][0].get("problems")


def reads(kind: str) -> tuple[set[str], dict[str, TypeAdapter[Any]]]:
    """The keys an operation of `kind` always has as a screen sends it, and what reads each key it declares."""
    always, by_key = set(), {}
    for key, hint in get_type_hints(SENT[kind], include_extras=True).items():
        if get_origin(hint) is Required:
            always.add(key)
        by_key[key] = TypeAdapter(get_args(hint)[0] if get_origin(hint) in (Required, NotRequired) else hint)
    return always, by_key


def fits(reader: TypeAdapter[Any], value: Any) -> bool:
    try:
        reader.validate_python(value, strict=True)
    except ValidationError:
        return False
    return True


def unread(key: str) -> list[dict[str, str]]:
    return [{"code": "unreadable", "message": door.WORDS.format(key=key)}]


# --- one case each, in words ------------------------------------------------------------------------------


def test_a_detail_nobody_can_read_is_left_out_and_the_dish_is_rung_in(hub, caplog):
    waiting(hub, "add_line", "o1")
    door._said.clear()
    with caplog.at_level(logging.WARNING, logger="pos.api.door"):
        dish = {"line_id": "L2", "item": "?", "request": GTC_QUART, "seat": "two", "note": ["no", "peanuts"], "qty": 2}
        became, held = send(hub, "add_line", "o1", dish)
    assert became == "stored" and "seat" not in held and "note" not in held and held["qty"] == 2
    line = hub.get("/orders/o1").json()["lines"]["L2"]
    assert (line["qty"], line["seat"], line["note"]) == (2, None, "") and line["priced"]["unit_price"]
    said = [record.getMessage() for record in caplog.records]
    assert len(said) == 2 and all("screen t1 sent a add_line whose" in line and "left out" in line for line in said)
    assert any("seat could not be read ('two')" in line for line in said)


def test_the_hubs_log_says_it_once_an_hour_for_a_screen_a_kind_and_a_key(hub, caplog, monkeypatch):
    waiting(hub, "add_line", "o1")
    door._said.clear()
    now = [1000.0]
    monkeypatch.setattr(door.time, "monotonic", lambda: now[0])

    def ring(n: int, device: str = "t1", **more: Any) -> None:
        op = payload(f"r{n}", "add_line", 60 + n, line_id=f"R{n}", item="?", request=GTC_QUART, **more)
        answer = hub.post("/orders/o1/ops", json=[{**op, "device": device, "hlc": str(HLC(T0 + 60 + n, 0, device))}])
        assert answer.status_code == 202 and answer.json()["accepted"] == [f"r{n}"], answer.text

    with caplog.at_level(logging.WARNING, logger="pos.api.door"):
        ring(1, seat="two")
        ring(2, seat="two")  # the same screen, the same key: a build that does it with every tap
        assert len(caplog.records) == 1
        ring(3, note=7)  # another key
        ring(4, device="t2", seat="two")  # another screen
        assert len(caplog.records) == 3
        now[0] += door.SAID_EVERY + 1
        ring(5, seat="two")
        assert len(caplog.records) == 4


@pytest.mark.parametrize(
    ("kind", "odd", "key"),
    [
        ("add_line", {"line_id": GONE}, "line_id"),  # a dish that is no dish
        ("set_line", {"line_id": 7}, "line_id"),
        ("void_line", {"line_id": ["L1"]}, "line_id"),
        ("move_line", {"line_id": None}, "line_id"),
        ("fire", {"course": ["1"]}, "course"),  # left out, it would send everything
        ("discount", {"line_id": 7}, "line_id"),  # left out, it would be on the whole check
        ("allergy", {"allergens": "peanut"}, "allergens"),  # left out, it would take the allergy off
        ("done", {"line_ids": "L1"}, "line_ids"),
    ],
)
def test_one_that_does_not_say_what_it_is_about_is_refused_and_the_screen_told(hub, kind, odd, key):
    data = {**waiting(hub, kind, "o1"), **odd}
    before = hub.get("/orders/o1").json()
    refused, told = send(hub, kind, "o1", {name: value for name, value in data.items() if value is not GONE})
    assert refused == "invalid_operation" and told == unread(key)
    assert key in told[0]["message"] and "Try again" in told[0]["message"]
    assert hub.get("/orders/o1").json() == before  # nothing was done
    # and what the screen rang in with it, in the same batch, is not held up
    again = payload("n1", kind, 60, **{name: value for name, value in data.items() if value is not GONE})
    answer = hub.post("/orders/o1/ops", json=[again, payload("n2", "set_field", 61, note="by the window")])
    assert answer.status_code == 202 and answer.json()["accepted"] == ["n2"], answer.text
    assert [r["op_id"] for r in answer.json()["refused"]] == ["n1"]
    assert hub.get("/orders/o1").json()["fields"]["note"] == "by the window"


@pytest.mark.parametrize(
    ("kind", "odd", "said"),
    [
        ("add_line", {"qty": "many"}, ("invalid_line", "bad_qty")),
        ("set_line", {"qty": [2]}, ("invalid_line", "bad_qty")),
        ("pay", {"amount": "plenty"}, ("invalid_payment", "bad_value")),
        ("pay", {"payment_id": GONE}, ("invalid_payment", "bad_request")),
        ("discount", {"discount_id": 7}, ("invalid_adjustment", "bad_request")),
        ("charge", {"charge_id": GONE}, ("invalid_adjustment", "bad_request")),
        ("move_line", {"to": "the bar"}, ("invalid_move", "not_arrived")),
        ("reopen", {"approval": ["a-token"]}, ("invalid_reopen", "needs_approval")),
        ("close", {"approval": ["a-token"]}, ("invalid_close", "needs_approval")),
        ("close", {"nothing_due": "yes"}, ("invalid_close", "needs_approval")),
    ],
)
def test_what_a_rule_judges_is_refused_by_the_rule_in_its_own_words(hub, kind, odd, said):
    data = {**waiting(hub, kind, "o1"), **odd}
    refused, told = send(hub, kind, "o1", {name: value for name, value in data.items() if value is not GONE})
    assert (refused, [problem["code"] for problem in told]) == (said[0], [said[1]])


def test_an_amount_sent_as_a_number_is_kept_as_the_text_it_stands_for(hub):
    waiting(hub, "pay", "o1")
    became, held = send(hub, "pay", "o1", {"payment_id": "P1", "method": "cash", "amount": 10, "tendered": 20.5})
    assert became == "stored" and (held["amount"], held["tendered"]) == ("10.00", "20.50")
    off = {**waiting(hub, "discount", "o2"), "kind": "amount", "value": 2}
    became, held = send(hub, "discount", "o2", off)
    assert became == "stored" and held["value"] == "2.00"


def test_a_managers_token_goes_no_further_than_the_rule_it_was_for(hub):
    waiting(hub, "set_field", "o1")
    became, held = send(hub, "set_field", "o1", {"note": "by the window", "approval": "a-token"})
    assert became == "stored" and held == {"note": "by the window"}


@pytest.mark.any_operation
def test_a_key_no_kind_declares_is_left_as_it_came(hub):
    """A newer screen may say more than this hub knows. The replay passes over it, and a hub that knows the
    key reads it when the log gets there."""
    waiting(hub, "set_line", "o1")
    became, held = send(hub, "set_line", "o1", {"line_id": "L1", "note": "cold", "colour": ["red"]})
    assert became == "stored" and held == {"line_id": "L1", "note": "cold", "colour": ["red"]}
    assert hub.get("/orders/o1").json()["lines"]["L1"]["note"] == "cold"


# --- every key of every kind ------------------------------------------------------------------------------


def test_the_door_knows_no_kind_and_no_key_that_is_not_declared():
    for table in (door.RULED, door.POINT):
        assert table.keys() <= KINDS
        for kind, keys in table.items():
            assert keys <= reads(kind)[1].keys(), kind
    # what is always there and no rule's is refused where it cannot be read: the dish an operation is about
    about = {kind: reads(kind)[0] - door.RULED.get(kind, frozenset()) for kind in KINDS}
    assert {kind: keys for kind, keys in about.items() if keys} == dict.fromkeys(
        ("add_line", "set_line", "void_line", "move_line"), {"line_id"}
    )
    # and the ids a rule refuses are the ones the replay passes over an operation without (`NAMED`)
    ruled_ids = {kind: reads(kind)[0] & door.RULED.get(kind, frozenset()) - {"to"} for kind in KINDS}
    assert {kind: keys | about[kind] for kind, keys in ruled_ids.items() if keys | about[kind]} == {
        kind: {key} for kind, key in NAMED.items()
    }


def cases(kind: str, *, few: bool = False) -> Iterator[tuple[str, str, Any]]:
    """Every key an operation of `kind` declares as a screen sends it, with each of `ODD` under it, and
    without it where it is always there: the order the case is tried on, the key, and what is under it.
    `few`: with two of `ODD` under each key, one that is a single value and one that holds others, turning
    through them from key to key."""
    always, by_key = reads(kind)
    for n, key in enumerate(sorted(by_key)):
        for m, odd in enumerate((*ODD, GONE)):
            if few and odd is not GONE and m % 5 != n % 5:
                continue
            if odd is not GONE or key in always:  # left out is how a screen sends a key that is not always there
                yield f"{kind}-{n}-{m}", key, odd


def waiting_each(c: TestClient, kind: str, orders: list[str]) -> dict[str, dict[str, Any]]:
    """`waiting`, for many orders: one is made through the hub, and each of `orders` is given the operations
    the hub stored for that one, under its own ids, straight into the log. A request apiece would take the
    test from seconds to minutes; what is tried here is the operation that comes after."""
    first = f"{kind}-first"
    asked = json.dumps(waiting(c, kind, first))
    log = c.app.state.store
    made = [*log.for_order(first), *log.for_order(f"{first}-to")]

    def own(o: str) -> list[Op]:
        return [
            Op(op.op_id.replace(first, o), op.order_id.replace(first, o), op.hlc, op.device, op.kind, data, op.v)
            for op in made
            for data in [json.loads(json.dumps(op.data).replace(first, o))]
        ]

    log.append([op for o in orders for op in own(o)])
    # a manager's PIN is typed for one order: each closed check to be opened again has its own
    typed = {o: managers_pin(c, o) if kind == "reopen" else {} for o in orders}
    return {o: {**json.loads(asked.replace(first, o)), **typed[o]} for o in orders}


@pytest.mark.parametrize("kind", sorted(KINDS))
def test_every_key_of_every_kind_with_something_odd_under_it(hub, kind):
    """In full on the log in memory. On PostgreSQL with two of `ODD` under each key: the door is the same
    code in front of either log, and what differs behind it (PostgreSQL reads the order as it stores, inside
    the transaction) is tried by any operation that gets through. In full on both, the test takes a minute."""
    (always, by_key), log = reads(kind), hub.app.state.store
    ruled, point = door.RULED.get(kind, frozenset()), door.POINT.get(kind, frozenset()) | always
    taxes, rules = massachusetts(), default_rules()
    tries = list(cases(kind, few=not isinstance(log, OpStore)))
    assert len(tries) >= len(by_key) * (len(ODD) if isinstance(log, OpStore) else 2)
    assert {key for _, key, _ in tries} == by_key.keys()
    less = {key: f"{kind}-less-{key}" for key in by_key}
    asked = waiting_each(hub, kind, ["asked", *less.values(), *(o for o, _, _ in tries)])
    # What becomes of the operation as a screen sends it, and of the same without each key it carries: an
    # operation with a detail left out is to be all that an operation without the detail is.
    plain = {None: plainly(send(hub, kind, "asked", asked["asked"]), "asked")}
    assert plain[None][0] == "stored", plain[None]
    for key, o in less.items():
        if key in asked[o] and key not in ruled | point:
            without = {name: value for name, value in asked[o].items() if name != key}
            plain[key] = plainly(send(hub, kind, o, without), o)
    for o, key, odd in tries:
        case = f"{kind}.{key} = {'not there' if odd is GONE else repr(odd)}"
        data = {**asked[o], key: odd}
        became = send(hub, kind, o, {name: value for name, value in data.items() if value is not GONE})
        state = log.state(o)  # the order reads, whatever became of it, and its check is reckoned
        assert state.snapshot() and check_for(state, taxes, rules), case
        if odd is not GONE and fits(by_key[key], odd):
            continue  # as declared: the door has nothing to say
        if key in ruled:
            assert became[0] != "invalid_operation", case  # the rule's to refuse, or to make something of
        elif key in point:
            assert became == ("invalid_operation", unread(key)), case
        else:
            assert plainly(became, o) == plain.get(key, plain[None]), case
            assert became[0] != "stored" or became[1].get(key) is None or became[1][key] != odd, case
    # and the lists every screen asks for are answered, with all of that in them
    for url in ("/orders?hours=24", "/floor"):
        assert hub.get(url).status_code == 200, (kind, url)


def plainly(became: tuple[str, Any], o: str) -> tuple[str, str]:
    """What became of an operation, with the order's own id taken out: to set beside another order's."""
    return became[0], json.dumps(became[1], sort_keys=True).replace(o, "#")


def op(o: str, at: int, kind: str, /, **data: Any) -> Op:
    return Op(f"{o}-{at}", o, HLC(T0 + at, 0, "a"), "a", kind, data)


# --- a log that holds one already -------------------------------------------------------------------------

EARLIER = {
    "add_line": {"line_id": "L9", "item": "Tea"},
    "move_line": {"line_id": "L1", "to": {"order_id": "o2", "line_id": "M1"}},
    "set_line": {"line_id": "L1"},
    "void_line": {"line_id": "L1"},
    "discount": {"discount_id": "D1", "reason": "loyalty", "kind": "percent", "value": "10"},
    "remove_discount": {"discount_id": "D0"},
    "charge": {"charge_id": "C1", "code": "auto_gratuity"},
    "remove_charge": {"charge_id": "C1"},
    "pay": {"payment_id": "P1", "method": "cash", "amount": "1.00"},
    "allergy": {"allergens": ["peanut"]},
    "done": {"station": "wok", "line_ids": ["L1"], "done": True},
}
"""An operation of each kind as a log holds it, for something odd to be put into."""


def an_order(o: str) -> list[Op]:
    """A table with a dish, a discount and the kitchen sent it: what an odd operation comes on top of."""
    tea = {"line_id": "L1", "item": "Tea", "priced": {"name": "Tea", "unit_price": "2.00"}}
    return [
        op(o, 0, "create", table="12"),
        op(o, 1, "add_line", **tea),
        op(o, 2, "discount", discount_id="D0", reason="loyalty", kind="percent", value="10"),
        op(o, 3, "fire", course="*"),
    ]


def held_already() -> Iterator[tuple[str, list[Op]]]:
    """Every kind with each of `ODD` under each key it declares, and without each key it carries: the case
    in words, and the order's operations with that one among them, once stamped after the others and once
    before them all (a screen whose clock ran slow)."""
    n = 0
    for kind in sorted(KINDS):
        for key in sorted(TypeAdapter(DECLARED[kind]).json_schema().get("properties", {})):
            for odd in (*ODD, GONE):
                data = {**EARLIER.get(kind, {}), key: odd}
                if odd is GONE and key not in EARLIER.get(kind, {}):
                    continue
                data = {name: value for name, value in data.items() if value is not GONE}
                for when in (10, -5):
                    n += 1
                    o = f"o{n}"
                    yield (
                        f"{kind}.{key} = {'not there' if odd is GONE else repr(odd)}",
                        [
                            *an_order(o),
                            Op(f"x{n}", o, HLC(T0 + when, 0, "x"), "x", kind, data),
                        ],
                    )


@pytest.mark.any_operation
def test_the_replay_passes_over_what_is_about_nothing_and_reads_what_comes_after():
    tea = {"item": "Tea", "priced": {"name": "Tea", "unit_price": "2.00"}}
    half_off = {"reason": "loyalty", "kind": "percent", "value": "50"}
    ops = [
        op("o1", 0, "create", table="12"),
        op("o1", 1, "add_line", line_id="L1", seat=2, course="1", **tea),
        op("o1", 2, "add_line", **tea),  # a dish that is no dish
        op("o1", 3, "set_line", line_id=["L1"], qty=5),  # five of no dish
        # a seat and a course nobody can read: the dish keeps the ones it has, and the note is taken
        op("o1", 4, "set_line", line_id="L1", seat="by the window", course=["2"], note="cold"),
        op("o1", 5, "fire", course=["1"]),  # sends nothing, rather than everything
        op("o1", 6, "discount", discount_id="D1", line_id=7, **half_off),  # on nothing, rather than on the whole check
        op("o1", 7, "discount", discount_id=7, **half_off),
        op("o1", 8, "pay", payment_id=None, method="cash", amount="1.00"),
        op("o1", 9, "void_line", line_id=7),
        op("o1", 10, "add_line", line_id="L2", seat="2", course=7, **{**tea, "item": ["Tea"]}),  # a dish with no name
        op("o1", 11, "set_field", note="by the window"),
    ]
    state = replay(ops, "o1")
    first, second = state.lines["L1"], state.lines["L2"]
    assert state.lines.keys() == {"L1", "L2"}
    assert (first.qty, first.seat, first.course, first.note, first.fired_at) == (1, 2, "1", "cold", None)
    assert (second.item, second.seat, second.course) == ("", None, None)
    assert (state.fired, state.discounts, state.payments) == ({}, {}, {})
    assert state.fields["note"] == "by the window"  # what came after was read
    assert state.applied == [f"o1-{at}" for at in (0, 1, 4, 10, 11)]
    assert check_for(state, massachusetts(), default_rules())["subtotal"] == "4.00"


@pytest.mark.any_operation
def test_a_log_that_holds_what_nobody_can_read_is_read_all_the_same():
    """Past the door, as a log from before it may hold them: the replay, what an order's answer is made of
    and its check. (PostgreSQL replays an order as it stores to it: a replay that does not fail is a log
    that still takes what is rung in on that order.)"""
    taxes, rules, tried = massachusetts(), default_rules(), 0
    for case, ops in held_already():
        try:
            state = replay(ops, ops[0].order_id)
            state.snapshot()
            check_for(state, taxes, rules)
        except Exception as failed:  # noqa: BLE001
            pytest.fail(f"{case}: {failed!r}")
        tried += 1
    assert tried > 4000
