"""The list of the day's checks late on a busy day: it is written once, and kept until something changes.

A screen that shows closed checks asks for `GET /orders?hours=24&brief=true` whenever the hub says an order
changed, at most once a second, and every home screen asks for the open ones the same way. The hub wrote the
whole list for every one of those reads, every check with every line, and only then found out that the
screen had it already: an answer of "nothing changed" cost what a full one did, and it grew with every
check of the day. With 600 checks one read was 80 ms of the hub's one processor, twenty screens reading
took all of it, and a dish rung in was answered after two seconds where it had been 20 ms (shift test of
2026-12-25: "live" finding 1, "dinein" finding 4).

Now the hub keeps the last answer to each list with what it was made of (`pos.api.orders.Lists`):

- nothing changed: the answer is the one kept, and not one check is looked at or written;
- one check changed: that check is written again and no other;
- twenty screens asking in the same moment are answered by one working (`pos.api.sales.OneWorking`);
- and the answer is byte for byte the one the hub wrote before, under the same ETag.

docs/finding-checks.md, "Late on a busy day". The PostgreSQL half needs POS_TEST_DATABASE_URL."""

from __future__ import annotations

import threading
from dataclasses import replace
from datetime import timedelta
from typing import Any

import pytest
from fastapi.testclient import TestClient

from pos import localtime
from pos.api import conditional
from pos.api import orders as orders_module
from pos.api.conditional import etag_of
from pos.api.orders import Stands
from pos.orders.adjustments import PricingRules
from pos.sync.oplog import OrderEntry
from pos.tax import massachusetts

from .conftest import T0, make_op
from .orders.test_day import BEER, DSN, PUPU, Hub
from .test_orders_index import day

HOUR = 3_600_000
NOW = T0 + HOUR  # the hub's clock: an hour after the first check of the made-up day was opened
DAY = {"hours": "24", "brief": "true"}  # what a screen that shows closed checks asks for
OPEN = {"status": "open", "brief": "true"}  # what every other home screen asks for
WAIT = 10  # seconds a test waits for what has to happen; far more than it takes


@pytest.fixture(params=["memory", "postgres"])
def h(request):
    if request.param == "memory":
        yield Hub(now=NOW)
        return
    if not DSN:
        pytest.skip("set POS_TEST_DATABASE_URL to run against PostgreSQL")
    import psycopg

    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, schema_migrations CASCADE")
    hub = Hub(now=NOW, postgres=DSN)
    yield hub
    hub.store.close()


def service(h: Hub) -> None:
    """Six checks that are closed (o0 to o5) and three that are open (open0 to open2), two dishes on each."""
    day(h.store, 6)
    day(h.store, 3, closed=False, at=10_000, prefix="open")


@pytest.fixture
def written(monkeypatch) -> list[str]:
    """The checks the hub wrote for a list, in the order it wrote them: one entry each time one is written."""
    wrote: list[str] = []
    real = orders_module.listed

    def listed(state: Any) -> dict[str, Any]:
        wrote.append(state.order_id)
        return real(state)

    monkeypatch.setattr(orders_module, "listed", listed)
    return wrote


def looked_at(h: Hub, monkeypatch) -> list[int]:
    """How many checks the hub took out of the log for each read that took any."""
    looked: list[int] = []
    real = h.store.views

    def views(entries: Any) -> Any:
        looked.append(len(entries))
        return real(entries)

    monkeypatch.setattr(h.store, "views", views)
    return looked


def ids(answer: Any) -> list[str]:
    assert answer.status_code == 200, answer.text
    return [order["order_id"] for order in answer.json()["orders"]]


# Nothing changed: nothing is worked out -------------------------------------------------------------------


def test_a_list_nothing_changed_in_is_answered_without_writing_or_reading_one_check(h, written, monkeypatch):
    service(h)
    first = h.c.get("/orders", params=DAY)
    assert sorted(ids(first)) == ["o0", "o1", "o2", "o3", "o4", "o5", "open0", "open1", "open2"]
    assert sorted(written) == sorted(ids(first))  # each check written once

    looked = looked_at(h, monkeypatch)
    packed, hashed = [], []
    monkeypatch.setattr(conditional.gzip, "compress", lambda *a, **k: packed.append(a) or b"")
    monkeypatch.setattr(conditional, "etag_of", lambda body: hashed.append(body) or "")
    again = h.c.get("/orders", params=DAY)
    assert again.status_code == 200 and again.content == first.content
    assert again.headers["etag"] == first.headers["etag"]
    unchanged = h.c.get("/orders", params=DAY, headers={"If-None-Match": first.headers["etag"]})
    assert unchanged.status_code == 304 and unchanged.content == b""
    assert unchanged.headers["etag"] == first.headers["etag"]
    # not one check was taken out of the log or written again, and nothing was compressed or hashed to find out
    assert len(written) == 9 and looked == [] and packed == [] and hashed == []


def test_one_check_changed_is_one_check_written_and_the_list_has_it(h, written):
    service(h)
    first = h.c.get("/orders", params=DAY)
    written.clear()
    h.store.append([make_op("add_line", "open1", at=60_000, line_id="L9", item="Tea")])
    after = h.c.get("/orders", params=DAY, headers={"If-None-Match": first.headers["etag"]})
    assert written == ["open1"]  # the one that changed, and no other
    assert after.headers["etag"] != first.headers["etag"]
    assert ids(after)[0] == "open1"  # newest activity first
    assert "L9" in after.json()["orders"][0]["lines"] and after.json()["cursor"] == h.store.cursor
    # the checks nobody touched are said as they were, to the letter
    before = {order["order_id"]: order for order in first.json()["orders"]}
    assert all(order == before[order["order_id"]] for order in after.json()["orders"][1:])
    # closed, it leaves the open checks and stays in the day's; each list is kept by itself
    assert "open1" in ids(h.c.get("/orders", params=OPEN))
    written.clear()
    h.store.append([make_op("close", "open1", at=61_000)])
    assert sorted(ids(h.c.get("/orders", params=OPEN))) == ["open0", "open2"]
    closed = {order["order_id"]: order["status"] for order in h.c.get("/orders", params=DAY).json()["orders"]}
    assert closed["open1"] == "closed" and len(closed) == 9
    assert written == ["open1"]  # written once for the day's list; the open ones lost a check and wrote none


def test_every_list_a_screen_asks_for_is_kept_by_itself(h, written):
    service(h)
    that_day = localtime.service_day_of(T0)  # the day of service the checks were opened in
    before = (that_day - timedelta(days=1)).isoformat()
    asked = (
        DAY,
        OPEN,
        {"day": that_day.isoformat(), "brief": "true"},
        {"day": before, "brief": "true"},
        {"status": "closed", **DAY},
    )
    first = [h.c.get("/orders", params=one) for one in asked]
    assert [len(ids(answer)) for answer in first] == [9, 3, 9, 0, 6]
    written.clear()
    again = [h.c.get("/orders", params=one) for one in asked]
    assert [answer.content for answer in again] == [answer.content for answer in first]
    assert written == []
    # `hours` adds nothing to a day (the app sends both): the day's list is one list, with it or without
    with_hours = h.c.get("/orders", params={"day": that_day.isoformat(), "hours": "24", "brief": "true"})
    assert with_hours.content == first[2].content and written == []


def test_the_list_says_the_log_s_cursor_as_it_is_whichever_check_moved_it(h, written):
    """The answer carries the log's cursor. A step on a check the list does not hold moves it all the same."""
    service(h)
    first = h.c.get("/orders", params=OPEN)
    assert first.json()["cursor"] == h.store.cursor
    h.store.append([make_op("set_field", "o0", at=70_000, guests=3)])  # a closed check: not on this list
    again = h.c.get("/orders", params=OPEN)
    assert again.json()["cursor"] == h.store.cursor == first.json()["cursor"] + 1
    assert again.json()["orders"] == first.json()["orders"] and again.headers["etag"] != first.headers["etag"]
    assert len(written) == 3  # the three open checks, once: nothing was written for the cursor


def test_two_readings_are_the_same_only_when_everything_a_list_is_made_of_is():
    """`Stands` is what tells a kept list from one that has to be written: each thing a list is made of
    is in it. A check is told by how far its history goes: `version`, and `tip` for a database that was
    rewound to another history with the same count."""
    taxes, rules = massachusetts(), PricingRules()
    checks = [OrderEntry("o1", "open", T0, T0 + 5, 7, "op-7"), OrderEntry("o2", "closed", T0, T0 + 9, 9, "op-9")]

    def stands(entries=checks, names=None, cursor=9, taxes=taxes, rules=rules) -> Stands:
        return Stands(list(entries), names or {}, cursor, taxes, rules)

    assert stands() == stands()
    assert stands(names={"o1": ["Wu"]}) == stands(names={"o1": ["Wu"]})
    assert stands() != stands(cursor=10)
    assert stands() != stands(names={"o1": ["Wu"]})
    assert stands(names={"o1": ["Wu"]}) != stands(names={"o1": ["Wu", "Chen"]})
    assert stands() != stands(taxes=massachusetts())  # as good as the same, and other objects: `Dues` goes by that
    assert stands() != stands(rules=PricingRules())
    assert stands() != stands(entries=checks[:1]) and stands() != stands(entries=checks[::-1])
    assert stands() != stands(entries=[replace(checks[0], version=8), checks[1]])
    assert stands() != stands(entries=[replace(checks[0], tip="another-7"), checks[1]])
    assert stands() != "how things stand"
    with pytest.raises(TypeError):
        hash(stands())  # nothing looks a reading up by a hash that would have to cover all of it


# The same answer as before, to the byte ---------------------------------------------------------------------


def test_the_kept_list_is_byte_for_byte_what_the_hub_wrote_before(h):
    """The list was one JSON text written whole (`polled`), tagged with a hash of its bytes; a screen that
    holds a list read before the hub was updated is still answered 304 for it. Nothing an app reads moved."""
    service(h)
    h.to_go("togo", NOW, name="Zoë 周", phone="781 555 0101")
    h.ring("togo", "L1", PUPU, NOW + 1)
    h.pay("togo", NOW + 2, "5.00")  # a deposit: the list says what is still to pay
    plain = h.c.get("/orders", params=DAY, headers={"Accept-Encoding": "identity"})
    assert "content-encoding" not in plain.headers
    said = plain.json()
    # as `polled` wrote it whole: the orders, then the cursor, nothing between the parts
    assert plain.content == conditional.as_json({"orders": said["orders"], "cursor": said["cursor"]})
    assert list(said) == ["orders", "cursor"] and list(said["orders"][0])[:3] == ["order_id", "status", "fields"]
    assert "Zoë 周".encode() in plain.content and plain.json()["cursor"] == h.store.cursor
    assert plain.headers["etag"] == etag_of(plain.content)
    assert [order.get("due") for order in plain.json()["orders"]][0] == h.check("togo")["due"]
    assert set(plain.json()["orders"][-1]["lines"]["L1"]) >= {"item", "qty", "fired", "sent_ms"}
    assert "priced" not in plain.text and '"request"' not in plain.text  # brief, as it was
    # compressed for a caller that takes it (the app does): the same list under the same tag
    packed = h.c.get("/orders", params=DAY, headers={"Accept-Encoding": "gzip"})
    assert packed.headers["content-encoding"] == "gzip" and packed.headers["etag"] == plain.headers["etag"]
    assert packed.content == plain.content and packed.headers["content-type"] == "application/json"
    assert packed.num_bytes_downloaded < len(plain.content)
    # and a list that is not `brief` is written as it was, every time: no screen asks for it
    whole = h.c.get("/orders", params={"hours": "24"})
    assert ids(whole) == ids(plain) and "priced" in whole.text
    assert whole.headers["etag"] == etag_of(whole.content) != plain.headers["etag"]


# What a list is made of beside the checks ---------------------------------------------------------------------


def test_a_closed_check_leaves_the_kept_list_when_its_day_is_over_and_an_open_one_stays(h, written):
    service(h)  # o0 was last touched at T0 + 3 ms, o1 a second later
    assert len(ids(h.c.get("/orders", params=DAY))) == 9
    h.now = T0 + 24 * HOUR + 500  # nothing was rung: the clock alone
    later = ids(h.c.get("/orders", params=DAY))
    assert "o0" not in later and len(later) == 8
    h.now = T0 + 48 * HOUR
    assert sorted(ids(h.c.get("/orders", params=DAY))) == ["open0", "open1", "open2"]
    assert len(written) == 9  # and no check was written again for it


def test_a_party_the_host_seats_is_named_on_the_kept_list_at_once(h, written, monkeypatch):
    """The names are on no check: they are read from the book and the waitlist (`names_by_check`). A list
    kept by the checks alone would go on saying that nobody sits there."""
    service(h)
    seated: dict[str, list[str]] = {}
    monkeypatch.setattr(orders_module, "names_by_check", lambda hub, order_ids: dict(seated))
    assert all("seated" not in order for order in h.c.get("/orders", params=OPEN).json()["orders"])
    written.clear()
    seated["open2"] = ["Linda P."]
    named = {order["order_id"]: order.get("seated") for order in h.c.get("/orders", params=OPEN).json()["orders"]}
    assert named == {"open0": None, "open1": None, "open2": ["Linda P."]} and written == ["open2"]
    seated["open2"] = ["Linda P.", "Wu"]
    named = {order["order_id"]: order.get("seated") for order in h.c.get("/orders", params=OPEN).json()["orders"]}
    assert named["open2"] == ["Linda P.", "Wu"] and written == ["open2", "open2"]


def test_what_is_still_to_pay_is_reckoned_again_when_the_taxes_are_other_ones(h, written):
    h.to_go("togo", NOW, name="Lee")
    h.ring("togo", "L1", BEER, NOW + 1)  # alcohol: the local option taxes it
    h.pay("togo", NOW + 2, "1.00")
    due = h.c.get("/orders", params=OPEN).json()["orders"][0]["due"]
    assert due == h.check("togo")["due"]
    h.c.app.state.taxes = massachusetts(local_option=False)  # the taxes were saved: other objects
    assert h.check("togo")["due"] != due
    assert h.c.get("/orders", params=OPEN).json()["orders"][0]["due"] == h.check("togo")["due"]
    assert written == ["togo", "togo"]


# Many at once, and what is kept ---------------------------------------------------------------------------


def test_twenty_screens_asking_in_the_same_moment_are_answered_by_one_working(h, monkeypatch):
    service(h)
    first = h.c.get("/orders", params=DAY)
    h.store.append([make_op("add_line", "open1", at=60_000, line_id="L9", item="Tea")])  # the feed tells them all

    wrote: list[str] = []
    began, finish, all_read = threading.Event(), threading.Event(), threading.Event()
    real_listed, real_names = orders_module.listed, orders_module.names_by_check
    reads = []

    def listed(state: Any) -> dict[str, Any]:
        wrote.append(state.order_id)
        began.set()
        assert finish.wait(WAIT)  # the one working is held here until every other screen has asked
        return real_listed(state)

    def names(hub: Any, order_ids: Any) -> dict[str, list[str]]:
        found = real_names(hub, order_ids)
        reads.append(1)
        if len(reads) == 20:
            all_read.set()
        return found

    monkeypatch.setattr(orders_module, "listed", listed)
    monkeypatch.setattr(orders_module, "names_by_check", names)
    got: dict[int, Any] = {}

    def ask(i: int) -> None:
        got[i] = TestClient(h.c.app).get("/orders", params=DAY, headers={"If-None-Match": first.headers["etag"]})

    threads = [threading.Thread(target=ask, args=(i,), daemon=True) for i in range(20)]
    threads[0].start()
    assert began.wait(WAIT)
    for thread in threads[1:]:
        thread.start()
    assert all_read.wait(WAIT)  # all twenty have looked how the checks stand; nineteen wait for the first
    finish.set()
    for thread in threads:
        thread.join(WAIT)
        assert not thread.is_alive()
    assert wrote == ["open1"]  # worked out once: one check written, once
    assert {answer.status_code for answer in got.values()} == {200} and len(got) == 20
    assert len({answer.content for answer in got.values()}) == 1 and "L9" in got[7].text
    assert len({answer.headers["etag"] for answer in got.values()}) == 1


def test_a_list_longer_than_the_hub_keeps_is_written_for_each_caller_as_before(h, written, monkeypatch):
    monkeypatch.setattr(orders_module, "KEPT_CHECKS", 4)
    service(h)
    first = h.c.get("/orders", params=DAY)
    again = h.c.get("/orders", params=DAY, headers={"If-None-Match": first.headers["etag"]})
    assert again.status_code == 304 and len(ids(first)) == 9
    assert len(written) == 18  # nine checks, written twice: nothing of so long a list stays in the hub's memory
    written.clear()
    assert len(ids(h.c.get("/orders", params=OPEN))) == 3 and len(ids(h.c.get("/orders", params=OPEN))) == 3
    assert len(written) == 3  # a list of three is kept


def test_the_hub_keeps_the_lists_asked_for_last_and_lets_the_others_go(h, written, monkeypatch):
    monkeypatch.setattr(orders_module, "KEPT_LISTS", 3)
    service(h)

    def ask(hours: str) -> int:
        """Asks for the list of that many hours, and says how many checks the hub has written so far."""
        assert len(ids(h.c.get("/orders", params={"hours": hours, "brief": "true"}))) == 9
        return len(written)

    assert [ask(hours) for hours in ("24", "23", "22", "21")] == [9, 18, 27, 36]  # four lists of the same checks
    assert [ask(hours) for hours in ("21", "22", "23")] == [36, 36, 36]  # the last three are kept
    assert ask("24") == 45  # the first was let go, and is written again; of the three, 21 was asked for longest ago
    assert [ask(hours) for hours in ("22", "23", "24")] == [45, 45, 45]
    assert ask("21") == 54


def test_a_list_that_could_not_be_written_is_not_kept_and_the_next_caller_gets_one(h, monkeypatch):
    service(h)
    real = orders_module.listed
    fails = [True]

    def listed(state: Any) -> dict[str, Any]:
        if fails[0]:
            raise LookupError("the database went away")
        return real(state)

    monkeypatch.setattr(orders_module, "listed", listed)
    with pytest.raises(LookupError):
        h.c.get("/orders", params=DAY)
    fails[0] = False
    assert len(ids(h.c.get("/orders", params=DAY))) == 9


def test_a_list_that_names_no_checks_is_refused_before_anything_is_looked_for(h, written):
    service(h)
    refused = h.c.get("/orders", params={"brief": "true"})
    assert refused.status_code == 422 and refused.json()["detail"]["error"] == "bad_window"
    assert h.c.get("/orders", params={"day": "2026-13-45", "brief": "true"}).status_code == 422
    assert written == []
