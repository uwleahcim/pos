"""A kitchen screen's look costs the hub next to nothing while nothing changed.

A screen looks whenever any order changes, once a second in the rush, and until 2026-12-25 the hub read
through every check of the last four hours at every look, for every screen: with 377 checks a look cost 20
to 88 ms of the hub's one core, and eight screens were a quarter of it (shift test of 2026-12-25, kitchen,
finding 5). Now the hub keeps what each check comes to on each screen while the check, what waits of it,
the clock and the settings leave it so (`pos.api.kitchen.Looks`): a look reads through the checks that
changed, a look while nothing changed through none, and screens that ask in the same moment wait for the one
that works it out.

What a screen is answered is the same to the letter as before. `as_before` is the answer worked out the old
way, every check read through; the first tests hold every screen of a made-up evening to it at every turn,
and to what the hub of before answered for the same evening (`AS_IT_WAS`), on both stores. What is said
otherwise since then is put back into the words of that hub first (`in_its_words`).
"""

from __future__ import annotations

import json
import os
import threading
import time
from collections import Counter
from functools import partial
from hashlib import blake2b
from typing import Any

import pytest
from fastapi.encoders import jsonable_encoder
from fastapi.testclient import TestClient

from pos.api.conditional import etag_of
from pos.api.kitchen import AHEAD_MS
from pos.printing import screen as screen_module
from pos.printing.finished import readies
from pos.printing.printers import clean_ticket_skips
from pos.printing.reading import SOON_MS
from pos.printing.screen import KEEP_MS, kitchen_screen
from pos.settings import DEFAULTS, SettingStore
from pos.sync.hlc import HLC
from pos.sync.oplog import OpStore

from ..conftest import T0
from . import evening as ev
from .test_held import CATERING, SATURDAY, START, release
from .test_stations import manager

DSN = os.environ.get("POS_TEST_DATABASE_URL")
MINUTE, HOUR = ev.MINUTE, ev.HOUR
WAIT = 10  # seconds a test waits for what has to happen; far more than it takes

AS_IT_WAS = {
    # what every screen was answered through the evening of so many checks by the hub as it stood before the
    # answers were kept (commit 3f0ac8f7), every answer's bytes run together: recorded there, with this test.
    # Recorded again on 2027-01-01, when a to-go order that was closed on an earlier day left the screens: this
    # evening begins at three in the morning on the restaurant's clock, so its day ends an hour into it. The
    # answers of before without the tickets of those orders are the answers of now, byte for byte.
    90: "64ba0e45751cad412e670d1fa6c6b8d5",
    36: "edffda08619820887355d6ff3bc57c56",
}


def as_before(c: TestClient, stations: str, *, passing: bool) -> bytes:
    """What the screen of `stations` is answered, worked out as the hub did at every look until 2026-12-25
    (`pos.api.kitchen.answer` as it stood): every check of the last four hours read through."""
    hub = c.app.state  # type: ignore[attr-defined]
    store = hub.store
    now_ms = store.now_ms()
    entries = {entry.order_id: entry for entry in store.index(status="open")}
    for more in (
        store.index(active_since=now_ms - KEEP_MS),
        store.index(promised=(now_ms - KEEP_MS, now_ms + AHEAD_MS)),
    ):
        for entry in more:
            entries.setdefault(entry.order_id, entry)
    printing = hub.printing
    settings = hub.settings.get("kitchen_screens")
    ready = partial(readies, takeout=printing.takeout_station(), skips=printing.skips)
    screen = kitchen_screen(
        store.views(list(entries.values())),
        [code for code in stations.split(",") if code],
        now_ms=now_ms,
        waiting=printing.not_yet(),
        takeout=printing.takeout_station(),
        skips=printing.skips,
        station_names=printing.station_names(),
        course_names=printing.course_names(),
        allergens=printing.allergen_names(),
        minutes=settings,
        passing=passing,
        readies=ready if settings["marks_ready"] else None,
    )
    body = json.dumps(screen, ensure_ascii=False, allow_nan=False, separators=(",", ":"), default=jsonable_encoder)
    return body.encode("utf-8")


def look(c: TestClient, path: str = "/kitchen/screen", stations: str = "wok", **headers: str) -> Any:
    """One look of a screen: the hub's answer. `**headers` as the screen sends them (`if_none_match=...`)."""
    sent = {name.replace("_", "-"): value for name, value in headers.items()}
    return c.get(path, params={"stations": stations} if stations else None, headers=sent)


def same_as_before(c: TestClient, path: str = "/kitchen/screen", stations: str = "wok") -> bytes:
    """Holds one screen's answer to the old way's, to the letter, and the look after it to a 304: the screen
    holds that answer, by the `ETag` the hub has always given those bytes."""
    was = as_before(c, stations, passing=path.endswith("pass"))
    first = look(c, path, stations)
    assert first.status_code == 200, first.text
    assert first.content == was, (path, stations)
    assert first.headers["etag"] == etag_of(was)
    again = look(c, path, stations, if_none_match=first.headers["etag"])
    assert (again.status_code, again.content, again.headers["etag"]) == (304, b"", first.headers["etag"])
    return was


def hub_in_memory(clock: list[int], **how: Any) -> TestClient:
    return ev.kitchen_hub(clock, store=OpStore(physical=lambda: clock[0]), **how)


def in_its_words(c: TestClient, answer: bytes) -> bytes:
    """An answer as it was said when `AS_IT_WAS` was recorded. Every dish that came after its course had gone
    (a table's second course, the next round of a tab) was marked as changed then, though the kitchen had never
    had it (`pos.printing.reading.changes_of`). Nobody changes a dish in this evening, so no answer has the
    mark now."""
    said = json.loads(answer)
    store = c.app.state.store  # type: ignore[attr-defined]
    for ticket in (*said["tickets"], *said["recent"]):
        lines = store.view(ticket["order_id"]).lines
        for line in ticket["lines"]:
            assert line["changed"] is False, line
            line["changed"] = not line["void"] and lines[line["line_id"]].modified_after_fire
    return json.dumps(said, ensure_ascii=False, separators=(",", ":")).encode("utf-8")


def through_the_evening(c: TestClient, clock: list[int], checks: int) -> tuple[str, int, int]:
    """Plays the evening into the hub and holds every screen to the old way at every turn: after every 23rd
    batch, then every quarter of an hour or so until the last ticket has left by itself, and through the day
    after, when the order taken for tomorrow comes due. Gives all the answers' bytes run together (their
    hash; in the words of the hub of `AS_IT_WAS`, `in_its_words`), how many tickets they listed, and the most
    the pass listed at once."""
    steps = ev.evening(checks)
    ticks = [*range(4 * HOUR, 9 * HOUR, 17 * MINUTE), *range(25 * HOUR, 33 * HOUR, 31 * MINUTE)]
    turns = sorted([(when, n, True) for n, (when, _, _) in enumerate(steps)] + [(tick, 0, False) for tick in ticks])
    said = blake2b(digest_size=16)
    listed = most = 0
    for when, n, sent in turns:
        if sent:
            ev.play(c, clock, [steps[n]])
            if n % 23:
                continue
        else:
            clock[0] = max(clock[0], T0 + when)
            c.app.state.printing.release_due()  # type: ignore[attr-defined]
        for path, stations in ev.SCREENS:
            was = same_as_before(c, path, stations)
            said.update(f"{when} {path} {stations} ".encode() + in_its_words(c, was))
            tickets = len(json.loads(was)["tickets"])
            listed += tickets
            most = max(most, tickets if (path, stations) == ("/kitchen/pass", "") else 0)
    return said.hexdigest(), listed, most


# --- the same to the letter ----------------------------------------------------------------------------------


def test_through_an_evening_every_screen_is_answered_to_the_letter_as_it_was_before():
    clock = [T0]
    c = hub_in_memory(clock)
    said, listed, most = through_the_evening(c, clock, 90)
    assert listed > 2000 and most > 30  # an evening with something on its screens
    assert said == AS_IT_WAS[90]


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run")
def test_a_shorter_evening_kept_in_postgres_is_answered_as_it_was_before_too():
    import psycopg

    from pos.printing.held import PgHeldTickets
    from pos.settings import PgSettingStore
    from pos.sync.pgstore import PgOpStore

    with psycopg.connect(DSN, autocommit=True) as conn:
        conn.execute(
            "DROP TABLE IF EXISTS ops, orders, ops_owed, order_number, held_ticket, setting, schema_migrations"
        )
    clock = [T0]
    store = PgOpStore(DSN, physical=lambda: clock[0])
    held, settings = PgHeldTickets(DSN), PgSettingStore(DSN, clock=lambda: clock[0] / 1000)
    try:
        c = ev.kitchen_hub(clock, store=store, held=held, settings=settings)
        assert through_the_evening(c, clock, 36)[0] == AS_IT_WAS[36]
    finally:
        store.close()
        held.close()
        settings.close()


def test_where_the_kitchen_marks_orders_ready_the_kept_answers_say_so_as_the_whole_ones_do():
    """The same evening with "The kitchen marks to-go orders Ready" on (docs/kitchen-screens.md): the orders
    leave the screens with their last mark, and until then a ticket's `readies` hangs on the other tickets
    of its order, on the takeout station, the skips and the clock."""
    clock = [T0]
    settings = SettingStore()
    settings.put("kitchen_screens", {**DEFAULTS["kitchen_screens"], "marks_ready": True})
    c = hub_in_memory(clock, settings=settings)
    said, listed, _ = through_the_evening(c, clock, 90)
    assert listed > 2000 and said != AS_IT_WAS[90]
    log = c.app.state.store.since(0)  # type: ignore[attr-defined]
    assert len([op for op in log if op.device == "kitchen"]) > 5  # an evening in which the kitchen did so


# --- a look reads through the checks that changed, and no other ------------------------------------------------


class Worked:
    """Which checks the hub read through for a screen, in the order it did: every check whose dishes it walked
    (`pos.printing.screen.tickets_due`, asked once for each). `hold()` stops the next one in the middle
    until `go` is set."""

    def __init__(self, monkeypatch: pytest.MonkeyPatch) -> None:
        self.orders: list[str] = []
        self.began, self.go = threading.Event(), threading.Event()
        self._holding = False
        self._lock = threading.Lock()
        plain = screen_module.tickets_due

        def tickets_due(state: Any) -> int | None:
            with self._lock:
                self.orders.append(state.order_id)
                held, self._holding = self._holding, False
            if held:
                self.began.set()
                assert self.go.wait(WAIT)
                for _ in range(500):
                    time.sleep(0)  # gives way (no time passes): whoever would work beside it gets to it first
            return plain(state)

        monkeypatch.setattr(screen_module, "tickets_due", tickets_due)

    def hold(self) -> None:
        self._holding = True

    def since(self) -> list[str]:
        """The checks read through since this was last asked."""
        with self._lock:
            orders, self.orders = self.orders, []
        return orders


def at_work(clock: list[int], **how: Any) -> TestClient:
    """A kitchen in the middle of a rush: fourteen checks rung in over twenty minutes, half an hour in."""
    c = hub_in_memory(clock, **how)
    ev.play(c, clock, [step for step in ev.evening(14, span_ms=20 * MINUTE) if step[0] <= 30 * MINUTE])
    return c


def mark(c: TestClient, clock: list[int], order_id: str, station: str, line: str, done: bool = True) -> None:
    """A cook at `station` marks a dish of the order made (or takes it back), now."""
    clock[0] += 1000
    said = {
        "op_id": f"{order_id}-{station}-{clock[0]}",
        "order_id": order_id,
        "hlc": str(HLC(clock[0], 0, f"k-{station}")),
        "device": f"k-{station}",
        "kind": "done",
        "data": {"station": station, "line_ids": [line], "done": done},
    }
    sent = c.post(f"/orders/{order_id}/ops", json=[said])
    assert sent.status_code == 202 and sent.json()["refused"] == [], sent.text


def waiting_at(c: TestClient, station: str) -> tuple[str, str]:
    """A dish nobody marked on the station's screen: its order and its line."""
    for ticket in look(c, stations=station).json()["tickets"]:
        for line in ticket["lines"]:
            if not line["done"] and not line["void"]:
                return ticket["order_id"], line["line_id"]
    raise AssertionError(f"nothing waits at {station}")


def test_a_look_while_nothing_changed_reads_through_no_check_again(monkeypatch: pytest.MonkeyPatch):
    clock = [T0]
    c = at_work(clock)
    worked = Worked(monkeypatch)
    first = look(c)
    assert first.status_code == 200 and len(set(worked.since())) >= 10  # the first look reads them all
    for _ in range(3):
        again = look(c, if_none_match=first.headers["etag"])
        assert again.status_code == 304 and worked.since() == []
    # nor for a screen that does not hold the answer: it is handed the same bytes, with nothing read again
    handed = look(c)
    assert (handed.status_code, handed.content) == (200, first.content) and worked.since() == []
    # and half a minute on, with nothing rung in: no ticket turned four hours old in between
    clock[0] += 30_000
    assert look(c, if_none_match=first.headers["etag"]).status_code == 304 and worked.since() == []
    same_as_before(c)


def test_a_look_after_one_check_changed_reads_through_that_check_alone(monkeypatch: pytest.MonkeyPatch):
    clock = [T0]
    c = at_work(clock)
    held = {station: look(c, stations=station).headers["etag"] for station in ("wok", "sushi", "bar")}
    order_id, line = waiting_at(c, "wok")
    worked = Worked(monkeypatch)
    mark(c, clock, order_id, "wok", line)
    changed = look(c, if_none_match=held["wok"])
    assert changed.status_code == 200 and worked.since() == [order_id]
    assert changed.content == as_before(c, "wok", passing=False)
    worked.since()  # (what the old way read through just now)
    # a screen the dish is not on cannot know that without reading the check: that one check, and it is
    # answered that it holds what there is
    for station in ("sushi", "bar"):
        theirs = json.loads(as_before(c, station, passing=False))
        if order_id not in [ticket["order_id"] for ticket in theirs["tickets"] + theirs["recent"]]:
            worked.since()
            assert look(c, stations=station, if_none_match=held[station]).status_code == 304
            assert worked.since() == [order_id]
    # a new check is read through once, and the others not again
    rung(c, clock, "new", "t1", {"table": "62", "order_type": "dine_in"}, (ev.CHICKEN, {}))
    worked.since()
    assert look(c).status_code == 200 and worked.since() == ["new"]
    assert look(c).status_code == 200 and worked.since() == []


def asked_together(c: TestClient, asks: list[tuple[str, str]]) -> tuple[list[threading.Thread], dict[int, Any]]:
    """Screens asking on threads of their own; what each was answered."""
    got: dict[int, Any] = {}

    def ask(n: int, path: str, stations: str) -> None:
        got[n] = look(c, path, stations)

    threads = [threading.Thread(target=ask, args=(n, *one), daemon=True) for n, one in enumerate(asks)]
    return threads, got


def every_reader_is_through(c: TestClient, monkeypatch: pytest.MonkeyPatch, count: int) -> threading.Event:
    """Set once `count` looks have read what waits of the orders sent ahead: the last thing a look reads of
    the hub before it works its answer out."""
    printing = c.app.state.printing  # type: ignore[attr-defined]
    plain, through, read, counting = printing.not_yet, threading.Event(), [0], threading.Lock()

    def not_yet() -> Any:
        found = plain()
        with counting:
            read[0] += 1
            if read[0] >= count:
                through.set()
        return found

    monkeypatch.setattr(printing, "not_yet", not_yet)
    return through


def test_screens_of_one_station_that_ask_together_cost_one_working_out(monkeypatch: pytest.MonkeyPatch):
    clock = [T0]
    c = at_work(clock)
    held = look(c).headers["etag"]
    order_id, line = waiting_at(c, "wok")
    mark(c, clock, order_id, "wok", line)
    worked = Worked(monkeypatch)
    threads, got = asked_together(c, [("/kitchen/screen", "wok")] * 4)
    worked.hold()
    threads[0].start()
    assert worked.began.wait(WAIT)  # the first is in the middle of the changed check
    through = every_reader_is_through(c, monkeypatch, 3)
    for thread in threads[1:]:
        thread.start()
    assert through.wait(WAIT)  # the three others have read how things stand, and found the first at work
    worked.go.set()
    for thread in threads:
        thread.join(WAIT)
        assert not thread.is_alive()
    assert worked.since() == [order_id]  # read through once, not once by each
    was = as_before(c, "wok", passing=False)
    assert [answer.status_code for answer in got.values()] == [200] * 4
    assert {answer.content for answer in got.values()} == {was}
    assert {answer.headers["etag"] for answer in got.values()} == {etag_of(was)} != {held}


def test_screens_of_different_stations_that_ask_together_each_read_through_the_changed_check_once(
    monkeypatch: pytest.MonkeyPatch,
):
    clock = [T0]
    c = at_work(clock)
    for path, stations in ev.SCREENS:
        look(c, path, stations)
    order_id, line = waiting_at(c, "wok")
    mark(c, clock, order_id, "wok", line)
    worked = Worked(monkeypatch)
    threads, got = asked_together(c, list(ev.SCREENS))
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join(WAIT)
        assert not thread.is_alive()
    assert worked.since() == [order_id] * len(ev.SCREENS)
    for n, (path, stations) in enumerate(ev.SCREENS):
        assert got[n].content == as_before(c, stations, passing=path.endswith("pass"))


def test_a_mark_made_while_a_look_is_worked_out_is_in_the_answer_of_whoever_asks_after_it(
    monkeypatch: pytest.MonkeyPatch,
):
    clock = [T0]
    c = at_work(clock)
    look(c)
    first, line = waiting_at(c, "wok")
    mark(c, clock, first, "wok", line)
    worked = Worked(monkeypatch)
    threads, got = asked_together(c, [("/kitchen/screen", "wok")] * 2)
    worked.hold()
    threads[0].start()
    assert worked.began.wait(WAIT)  # the first look is being worked out, of the kitchen as it stood
    second, other = waiting_at(c, "sushi")
    worked.since()
    mark(c, clock, second, "sushi", other)  # a cook taps meanwhile
    mark(c, clock, first, "wok", line, done=False)
    through = every_reader_is_through(c, monkeypatch, 1)
    threads[1].start()  # and a screen asks after the taps
    assert through.wait(WAIT)
    worked.go.set()
    for thread in threads:
        thread.join(WAIT)
        assert not thread.is_alive()
    assert got[1].content == as_before(c, "wok", passing=False)  # with both taps in it
    same_as_before(c)


# --- what lets a kept answer go --------------------------------------------------------------------------------


def test_a_ticket_leaves_a_kept_answer_in_the_millisecond_it_is_four_hours_old(monkeypatch: pytest.MonkeyPatch):
    clock = [T0]
    c = at_work(clock)
    worked = Worked(monkeypatch)
    oldest = look(c).json()["tickets"][0]
    assert oldest["since_ms"] < look(c).json()["tickets"][1]["since_ms"]
    clock[0] = oldest["since_ms"] + KEEP_MS - 1
    assert look(c).json()["tickets"][0]["id"] == oldest["id"]
    worked.since()
    clock[0] += 1  # four hours to the millisecond: still on, and nothing read again
    assert look(c).json()["tickets"][0]["id"] == oldest["id"] and worked.since() == []
    same_as_before(c)
    worked.since()
    clock[0] += 1
    assert oldest["id"] not in [ticket["id"] for ticket in look(c).json()["tickets"]]
    assert worked.since() == [oldest["order_id"]]  # the one check the clock changed, and no other
    same_as_before(c)
    clock[0] -= 1  # a clock that was set back a moment: the ticket is on again, as it would have been
    assert look(c).json()["tickets"][0]["id"] == oldest["id"]
    for path, stations in ev.SCREENS:
        same_as_before(c, path, stations)


def test_where_nothing_prints_an_order_sent_ahead_comes_onto_a_kept_answer_by_the_clock():
    clock = [T0 + 100]
    c = hub_in_memory(clock, printers=())

    def op(op_id: str, kind: str, at: int, **data: Any) -> dict[str, Any]:
        stamp = str(HLC(T0 + at, 0, "t1"))
        return {"op_id": op_id, "order_id": "o1", "hlc": stamp, "device": "t1", "kind": kind, "data": data}

    dish = op("o1-1", "add_line", 1, line_id="L1", item="?", request=ev.CHICKEN)
    sent = c.post("/orders/o1/ops", json=[op("o1-open", "create", 0, **CATERING), dish, op("o1-fire", "fire", 50)])
    assert sent.status_code == 202 and sent.json()["refused"] == [], sent.text
    for when, there in ((T0 + 100, False), (START - SOON_MS - 1, False), (START - SOON_MS, True), (START, True)):
        clock[0] = when
        for _ in range(2):  # (the second look is the kept one)
            assert bool(look(c).json()["tickets"]) is there
            same_as_before(c)
    # moved to a later hour after it came on: off again until then, with no ticket printed to say so
    clock[0] = START + 10 * MINUTE
    later = op("o1-later", "set_field", START + 10 * MINUTE - T0, promised_at=SATURDAY + 2 * HOUR)
    assert c.post("/orders/o1/ops", json=[later]).json()["refused"] == []
    due = START + 2 * HOUR - SOON_MS
    for when, there in ((START + HOUR, False), (due - 1, False), (due, True), (due + HOUR, True)):
        clock[0] = when
        for _ in range(2):
            assert bool(look(c).json()["tickets"]) is there
            same_as_before(c)
    clock[0] = due - 1  # and a clock that was set back a moment: it has not come yet, as it had not
    assert look(c).json()["tickets"] == []
    same_as_before(c)


def test_a_ticket_that_printed_at_its_time_comes_onto_a_kept_answer_though_no_order_changed():
    clock = [T0 + 100]
    c = hub_in_memory(clock)

    def op(op_id: str, kind: str, at: int, **data: Any) -> dict[str, Any]:
        stamp = str(HLC(T0 + at, 0, "t1"))
        return {"op_id": op_id, "order_id": "o1", "hlc": stamp, "device": "t1", "kind": kind, "data": data}

    dish = op("o1-1", "add_line", 1, line_id="L1", item="?", request=ev.CHICKEN)
    sent = c.post("/orders/o1/ops", json=[op("o1-open", "create", 0, **CATERING), dish, op("o1-fire", "fire", 50)])
    assert sent.status_code == 202 and sent.json()["refused"] == [], sent.text
    assert look(c).json()["tickets"] == [] and look(c, stations="takeout").json()["tickets"] == []
    clock[0] = START
    assert look(c).json()["tickets"] == []  # its time has come and its ticket is not on paper yet
    cursor = c.app.state.store.cursor  # type: ignore[attr-defined]
    assert release(c)
    assert c.app.state.store.cursor == cursor  # type: ignore[attr-defined]
    assert [ticket["order_id"] for ticket in look(c).json()["tickets"]] == ["o1"]
    for path, stations in ev.SCREENS:
        same_as_before(c, path, stations)


def rung(c: TestClient, clock: list[int], order_id: str, device: str, how: dict[str, Any], *said: Any) -> None:
    """A check rung in and sent now from `device`: each of `said` is a dish (its request, then what its line
    says besides) or an operation by its kind (`("allergy", {...})`)."""
    clock[0] += 1000
    ops = [("create", how)]
    for n, (what, more) in enumerate(said, 1):
        dish = isinstance(what, dict)
        ops.append(("add_line", {"line_id": f"L{n}", "item": "?", "request": what, **more}) if dish else (what, more))
    batch = [
        {
            "op_id": f"{order_id}-{n}",
            "order_id": order_id,
            "hlc": str(HLC(clock[0] + n, 0, device)),
            "device": device,
            "kind": kind,
            "data": data,
        }
        for n, (kind, data) in enumerate([*ops, ("fire", {"course": "*"})])
    ]
    clock[0] += len(batch)
    sent = c.post(f"/orders/{order_id}/ops", json=batch)
    assert sent.status_code == 202 and sent.json()["refused"] == [], sent.text


def test_a_setting_saved_is_in_the_next_look(monkeypatch: pytest.MonkeyPatch):
    clock = [T0]
    settings = SettingStore()
    c = at_work(clock, settings=settings)
    # a table with an allergy and a dessert, a tab rung in at the bar's own screen, and an order to go
    table = {"table": "61", "order_type": "dine_in", "server": "Amy", "guests": 2}
    told = ("allergy", {"seat": 1, "allergens": ["peanut"], "note": ""})
    rung(c, clock, "s1", "t1", table, told, (ev.CHICKEN, {"seat": 1, "course": "3"}), (ev.BEER, {"course": "3"}))
    rung(c, clock, "s2", "bar1", {"tab": True, "order_type": "dine_in", "customer_name": "Pat Example"}, (ev.BEER, {}))
    to_go = {"order_type": "takeout", "channel": "phone", "customer_name": "Sam Sample"}
    rung(c, clock, "s3", "t1", to_go, (ev.CHICKEN, {}), (ev.ROLL, {}))
    boss = manager(c)
    before = {one: look(c, *one).content for one in ev.SCREENS}
    worked = Worked(monkeypatch)

    def looked_again() -> list[tuple[str, str]]:
        """The screens whose answer is another now, each held to the old way's."""
        changed = [one for one in ev.SCREENS if same_as_before(c, *one) != before[one]]
        before.update({one: look(c, *one).content for one in ev.SCREENS})
        return changed

    # the minutes a ticket turns amber and red after: every screen says them, and no check is read through for it
    worked.since()
    assert c.put("/settings/kitchen_screens", json={"warn": 7, "late": 12}, headers=boss).status_code == 200
    said = look(c).json()
    assert (said["warn"], said["late"]) == (7, 12) and worked.since() == []
    assert looked_again() == list(ev.SCREENS)
    # the kitchen marks to-go orders Ready from now on: the buttons that would do it say so, and no longer
    # once a manager turns it off
    assert c.put("/settings/kitchen_screens", json={"marks_ready": True}, headers=boss).status_code == 200
    assert {("/kitchen/screen", "takeout"), ("/kitchen/pass", "")} <= set(looked_again())
    assert "s3" in [one["order_id"] for one in look(c, stations="takeout").json()["tickets"] if one.get("readies")]
    assert c.put("/settings/kitchen_screens", json={"marks_ready": False}, headers=boss).status_code == 200
    assert {("/kitchen/screen", "takeout"), ("/kitchen/pass", "")} <= set(looked_again())
    # the bar's own screen prints at the bar after all: what it rang in is on the bar's screen now
    settings.put("ticket_skips", clean_ticket_skips({"screens": []}))
    assert ("/kitchen/screen", "bar") in looked_again()
    # the bags are packed at the sushi bar from now on
    settings.put("printers", {**DEFAULTS["printers"], "takeout_station": "sushi"})
    assert {("/kitchen/screen", "sushi"), ("/kitchen/screen", "takeout")} <= set(looked_again())
    # what the menu calls a station, a course and an allergen
    printing = c.app.state.printing  # type: ignore[attr-defined]
    names, courses, allergens = printing.station_names(), printing.course_names(), printing.allergen_names()
    monkeypatch.setattr(printing, "station_names", lambda: {**names, "bar": "The long bar"})
    assert ("/kitchen/screen", "wok") in looked_again()  # (its tickets say who else cooks for them)
    assert look(c, stations="bar").json()["stations"] == [{"code": "bar", "name": "The long bar"}]
    monkeypatch.setattr(printing, "course_names", lambda: {**courses, "3": "Sweets"})
    assert ("/kitchen/pass", "") in looked_again()
    monkeypatch.setattr(printing, "allergen_names", lambda: {code: f"NO {name}" for code, name in allergens.items()})
    assert ("/kitchen/pass", "") in looked_again()


def test_a_look_asks_once_where_a_sending_screen_prints_however_many_dishes_it_sent(
    monkeypatch: pytest.MonkeyPatch,
):
    """Where a screen prints no ticket is a setting, read whole at each asking: asked for at every dish, it
    was nearly half of what a look cost."""
    clock = [T0]
    c = at_work(clock)
    printing = c.app.state.printing  # type: ignore[attr-defined]
    plain, asked = printing.skips, Counter[str]()

    def skips(device: str) -> frozenset[str]:
        asked[device] += 1
        return plain(device)

    monkeypatch.setattr(printing, "skips", skips)
    board = look(c, "/kitchen/pass", "").json()  # the first look of a screen: every check is read through
    sent = sum(len(ticket["lines"]) for ticket in board["tickets"] + board["recent"])
    assert sent > 3 * len(asked) and set(asked.values()) == {1}, (sent, asked)
    order_id, line = waiting_at(c, "wok")
    mark(c, clock, order_id, "wok", line)
    asked.clear()  # and a look that reads through the one check that changed, and holds the others to it
    assert look(c, "/kitchen/pass", "").status_code == 200 and set(asked.values()) == {1}, asked
    same_as_before(c, "/kitchen/pass", "")


# --- what is kept ----------------------------------------------------------------------------------------------


def test_the_stations_in_another_order_are_the_same_screen_and_the_pass_of_them_is_another():
    clock = [T0]
    c = at_work(clock)
    one, other = look(c, stations="wok,sushi"), look(c, stations="sushi, wok,sushi")
    assert one.content == other.content == as_before(c, "sushi,wok", passing=False)
    passed = look(c, "/kitchen/pass", "wok,sushi")
    assert passed.content == as_before(c, "wok,sushi", passing=True) != one.content
    assert len(c.app.state.kitchen_looks) == 2  # type: ignore[attr-defined]


def test_only_so_many_screens_answers_are_kept_and_one_let_go_is_worked_out_again():
    from pos.api.kitchen import SCREENS_KEPT

    clock = [T0]
    c = at_work(clock)
    first = look(c).content
    for n in range(SCREENS_KEPT + 5):  # somebody asks for screens nobody has
        assert look(c, stations=f"wok,s{n}").status_code == 200
    assert len(c.app.state.kitchen_looks) == SCREENS_KEPT  # type: ignore[attr-defined]
    assert look(c).content == first == as_before(c, "wok", passing=False)


def test_a_caller_that_takes_no_gzip_is_handed_the_same_bytes():
    clock = [T0]
    c = at_work(clock)
    plain = look(c, "/kitchen/pass", "", accept_encoding="identity")
    packed = look(c, "/kitchen/pass", "")
    assert "content-encoding" not in plain.headers and packed.headers["content-encoding"] == "gzip"
    assert plain.content == packed.content == as_before(c, "", passing=True)
    assert plain.headers["etag"] == packed.headers["etag"] == etag_of(plain.content)


# --- the clock of one look -------------------------------------------------------------------------------------


def test_a_look_notes_between_which_moments_what_it_saw_stands():
    from pos.printing.screen import Look

    seen = Look(1000)
    assert seen.stands(0) and seen.stands(10**15)  # nothing was asked of the clock: it stands whenever
    assert seen.reached(1000) and seen.reached(400) and not seen.reached(1001) and not seen.reached(5000)
    assert (seen.since, seen.until) == (1000, 1001)
    assert seen.stands(1000) and not seen.stands(999) and not seen.stands(1001)
    wide = Look(1000)
    assert wide.reached(200) and not wide.reached(9000)
    assert [wide.stands(at) for at in (199, 200, 1000, 8999, 9000)] == [False, True, True, True, False]
