"""Only a table's check is coursed (pos.orders.coursed).

Mike, 2026-12-01: "no coursing for to go orders and tab orders. Only for dinning in". So a to-go order's
dish and a bar tab's carry no course, a fire on either sends everything that was not sent, and no ticket and
no kitchen screen of theirs says a course. A tab that sits down is its table's check, and coursed from then
on.

The first tests send operations through the hub the way a screen does and read what the log kept; the last
ones read the paper and the kitchen's screen, for a check whose dishes carry a course from before the rule."""

from __future__ import annotations

import pytest
from fastapi.testclient import TestClient

import pos.api.app as hub
from pos.orders.coursed import course_ops, is_coursed
from pos.sync.hlc import HLC
from pos.sync.oplog import OpStore

from ..conftest import T0, make_op, servers_void
from ..printing.fake_printer import decode
from ..printing.test_other_stations import BEER, CHICKEN, kitchen

TABLE = {"table": "12", "order_type": "dine_in", "guests": 2}
TO_GO = {"order_type": "takeout", "channel": "phone", "customer_name": "Lee"}
TAB = {"tab": True, "order_type": "dine_in", "customer_name": "Linda"}


def op(order_id: str, kind: str, at: int, **data) -> dict:
    """One operation of the screen t1, stamped `at` milliseconds in."""
    return {
        "op_id": f"{order_id}-{kind}-{at}",
        "order_id": order_id,
        "hlc": str(HLC(T0 + at, 0, "t1")),
        "device": "t1",
        "kind": kind,
        "data": data,
    }


def dish(order_id: str, line_id: str, at: int, request: dict = CHICKEN, **data) -> dict:
    return op(order_id, "add_line", at, line_id=line_id, item="?", request=request, **data)


def post(c: TestClient, *ops: dict) -> None:
    answer = c.post(f"/orders/{ops[0]['order_id']}/ops", json=list(ops))
    assert answer.status_code == 202 and answer.json()["refused"] == [], answer.text


def lines(c: TestClient, order_id: str) -> dict:
    return c.get(f"/orders/{order_id}").json()["lines"]


def courses(c: TestClient, order_id: str) -> dict[str, str | None]:
    return {line_id: line["course"] for line_id, line in lines(c, order_id).items()}


def sent(c: TestClient, order_id: str) -> list[str]:
    return sorted(line_id for line_id, line in lines(c, order_id).items() if line["fired"])


def fires(c: TestClient, order_id: str) -> list[str]:
    """The course each fire of the check names in the log, oldest first."""
    return [op.data.get("course", "*") for op in c.app.state.store.for_order(order_id) if op.kind == "fire"]


def papers(c: TestClient) -> list[list[str]]:
    """The words of every ticket the hub printed, oldest first."""
    return [decode(job.data).text for job in c.app.state.printing.store.all()]


def before_the_rule(monkeypatch: pytest.MonkeyPatch, c: TestClient, *ops: dict) -> None:
    """These operations stored as a hub older than the rule kept them: with their courses."""
    with monkeypatch.context() as older:
        older.setattr(hub, "course_ops", lambda store, ops: ops)
        post(c, *ops)


def test_which_checks_are_coursed():
    assert is_coursed(TABLE)
    assert is_coursed({})  # eaten in, where nothing says otherwise
    assert not is_coursed(TO_GO)
    assert not is_coursed({"order_type": "delivery"})
    assert not is_coursed(TAB)
    # a tab that sat down is its table's check, and so is one that was opened as a tab and is eaten in there
    assert is_coursed({**TAB, "table": "12"})
    # a to-go order is never coursed, whatever else it carries
    assert not is_coursed({**TO_GO, "table": "12"})
    assert not is_coursed({**TAB, "order_type": "takeout"})


def test_a_table_keeps_its_courses():
    c = kitchen("wok", "bar")
    post(c, op("o1", "create", 0, **TABLE), dish("o1", "L1", 1, course="1"), dish("o1", "L2", 2, course="2"))
    assert courses(c, "o1") == {"L1": "1", "L2": "2"}
    post(c, op("o1", "fire", 10, course="1"))
    assert sent(c, "o1") == ["L1"] and fires(c, "o1") == ["1"]
    post(c, op("o1", "set_line", 20, line_id="L2", course="3", rank=5))
    assert courses(c, "o1")["L2"] == "3"


@pytest.mark.parametrize("opened", [TO_GO, TAB], ids=["a to-go order", "a bar tab"])
def test_a_dish_there_carries_no_course(opened: dict):
    c = kitchen("wok", "bar")
    # as one batch, the way a new to-go order or tab comes: its create, then its first dish
    post(c, op("o1", "create", 0, **opened), dish("o1", "L1", 1, course="1", seat=1, note="no onions"))
    post(c, dish("o1", "L2", 2, course="2"))
    assert courses(c, "o1") == {"L1": None, "L2": None}
    kept = lines(c, "o1")["L1"]
    assert (kept["seat"], kept["note"]) == (1, "no onions")  # nothing else of the dish is touched
    # dragged under another course on a screen that still lists them: its place is kept, the course is not
    post(c, op("o1", "set_line", 20, line_id="L2", course="3", rank=0.5))
    line = lines(c, "o1")["L2"]
    assert (line["course"], line["rank"]) == (None, 0.5)
    assert all("course" not in op.data for op in c.app.state.store.for_order("o1") if op.kind != "fire")


@pytest.mark.parametrize("opened", [TO_GO, TAB], ids=["a to-go order", "a bar tab"])
def test_a_fire_there_sends_everything(opened: dict):
    c = kitchen("wok", "bar")
    post(c, op("o1", "create", 0, **opened), dish("o1", "L1", 1, course="1"), dish("o1", "L2", 2, BEER, course="2"))
    post(c, op("o1", "fire", 10, course="1", by="Amy", by_id="s1"))
    assert sent(c, "o1") == ["L1", "L2"]
    assert fires(c, "o1") == ["*"]  # and the log says so: every hub and every screen reads it the same
    # a fire for everything is left as it came
    post(c, dish("o1", "L3", 20), op("o1", "fire", 30, course="*"), dish("o1", "L4", 40), op("o1", "fire", 50))
    assert sent(c, "o1") == ["L1", "L2", "L3", "L4"]
    assert fires(c, "o1") == ["*", "*", "*"]


def test_a_dish_on_hold_still_stays_back_on_a_tab():
    """Holding one dish back is not coursing (docs/hold.md): a tab keeps it."""
    c = kitchen("wok", "bar")
    post(c, op("o1", "create", 0, **TAB), dish("o1", "L1", 1, BEER), dish("o1", "L2", 2))
    post(c, op("o1", "set_line", 5, line_id="L2", on_hold=True, by="Ben", by_id="s2"))
    post(c, op("o1", "fire", 10, course="*"))
    assert sent(c, "o1") == ["L1"]
    post(c, op("o1", "fire", 20, course="*"))
    assert sent(c, "o1") == ["L1", "L2"]


def test_a_tab_that_sits_down_is_coursed_from_then_on():
    c = kitchen("wok", "bar")
    post(c, op("o1", "create", 0, **TAB), dish("o1", "L1", 1, BEER, course="drinks"))
    post(c, op("o1", "fire", 5, course="drinks"))
    assert courses(c, "o1") == {"L1": None} and fires(c, "o1") == ["*"]
    # the party sits down, and its entree is rung in the same breath
    post(c, op("o1", "set_field", 10, table="12", guests=2), dish("o1", "L2", 11, course="2"))
    post(c, dish("o1", "L3", 12, course="3"))
    assert courses(c, "o1") == {"L1": None, "L2": "2", "L3": "3"}
    post(c, op("o1", "fire", 20, course="2"))
    assert sent(c, "o1") == ["L1", "L2"] and fires(c, "o1") == ["*", "2"]


def test_fewer_of_a_sent_dish_still_goes_to_the_kitchen(monkeypatch: pytest.MonkeyPatch):
    """A screen changes how many of a sent dish with "void it, add the rest, fire its course". On a to-go
    order whose dish carries a course from before the rule, the rest loses the course as it is written: the
    fire must not be left naming it, or the rest would never be sent."""
    c = kitchen("wok", "bar", settings=servers_void())
    before_the_rule(
        monkeypatch,
        c,
        op("o1", "create", 0, **TO_GO),
        dish("o1", "L1", 1, course="1", qty=3),
        op("o1", "fire", 2, course="1"),
    )
    assert courses(c, "o1") == {"L1": "1"} and fires(c, "o1") == ["1"]
    post(
        c,
        op("o1", "void_line", 10, line_id="L1", reason="kitchen-error", by="Amy", by_id="s1"),
        dish("o1", "L2", 11, course="1", qty=2, replaces="L1"),
        op("o1", "fire", 12, course="1"),
    )
    kept = lines(c, "o1")
    assert (kept["L2"]["course"], kept["L2"]["fired"], kept["L2"]["qty"]) == (None, True, 2)
    assert fires(c, "o1") == ["1", "*"]  # what was written before stays as it was written


def test_a_check_the_hub_never_heard_of_is_left_as_it_is():
    """A screen's later batch can reach the hub before the one that opened the check: nothing says what
    kind of check it is, so nothing is taken off."""
    line = make_op("add_line", order_id="o9", at=1, line_id="L1", item="x", course="1")
    fire = make_op("fire", order_id="o9", at=2, course="1")
    assert course_ops(OpStore(), [line, fire]) == [line, fire]
    assert [op.data.get("course") for op in course_ops(OpStore(), [line, fire])] == ["1", "1"]
    # and a batch that names no course is handed back untouched, with nothing read
    plain = [make_op("add_line", order_id="o9", at=1, line_id="L1", item="x"), make_op("fire", order_id="o9", at=2)]
    assert course_ops(None, plain) is plain  # type: ignore[arg-type]


def test_the_ticket_of_a_table_says_its_course_and_no_other_does(monkeypatch: pytest.MonkeyPatch):
    c = kitchen("wok", "bar")
    post(c, op("t1", "create", 0, **TABLE), dish("t1", "L1", 1, course="1"), op("t1", "fire", 2, course="1"))
    assert any("Course: Appetizers" in paper for paper in papers(c))

    for order_id, opened in (("g1", TO_GO), ("b1", TAB)):
        c = kitchen("wok", "bar")
        # rung in before the rule: every dish under the course a new dish went to then
        before_the_rule(monkeypatch, c, op(order_id, "create", 0, **opened), dish(order_id, "L1", 1, course="1"))
        post(c, op(order_id, "fire", 10, course="*"))
        printed = papers(c)
        assert len(printed) == 1 and not [line for line in printed[0] if "Course" in line], printed
        assert courses(c, order_id) == {"L1": "1"}  # the log is as it was: only what is read leaves it out


def test_the_kitchen_screen_says_a_course_for_a_table_alone(monkeypatch: pytest.MonkeyPatch):
    c = kitchen("wok", "bar")
    post(c, op("t1", "create", 0, **TABLE), dish("t1", "L1", 1, course="1"), op("t1", "fire", 2, course="1"))
    before_the_rule(monkeypatch, c, op("g1", "create", 3, **TO_GO), dish("g1", "L1", 4, course="1"))
    before_the_rule(monkeypatch, c, op("b1", "create", 5, **TAB), dish("b1", "L1", 6, course="1"))
    post(c, op("g1", "fire", 10, course="*"))
    post(c, op("b1", "fire", 11, course="*"))
    shown = c.get("/kitchen/screen", params={"stations": "wok"}).json()["tickets"]
    assert {ticket["order_id"]: ticket["course"] for ticket in shown} == {"t1": "Appetizers", "g1": "", "b1": ""}
