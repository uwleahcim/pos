"""Audit of 2026-11-29, 4.3: a hub that stops, stops.

Five loops ran for as long as the hub's process did, with no way to end one: the asking of Twilio for the
texts that came, GloriaFood's minute, Shipday's round, the look at the PBX's recordings and the printers'
second chance. A hub told to stop left them running into a database it had already let go of, and the
connections to the services it asks stayed open behind it. Each loop now ends when it is told to, in the
middle of its wait, and the hub tells them all as it stops."""

from __future__ import annotations

import threading
from collections.abc import Iterator
from contextlib import contextmanager

import httpx
from fastapi import FastAPI
from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.maps import Lookups
from pos.menu.service import MenuService, load_definitions
from pos.online.inbox import Inbox
from pos.online.service import OnlineOrders
from pos.online.wayin import WayIn
from pos.phones.recordings import Recordings, RecordingStore
from pos.printing.service import PrintService
from pos.settings import SettingStore
from pos.shipday.board import ShipdayBoard
from pos.sync.oplog import OpStore
from pos.tax import massachusetts
from pos.texts import Listener, Texts, TextStore
from pos.twilio import TwilioConfig, TwilioMessenger

from .online.hub import FakeFood
from .phones.test_recordings import FakePbx
from .shipday.fake import FakeShipday
from .test_map_services_held import Atlas, Lister
from .test_text_inbox import ACCOUNT, FROM, TOKEN, FakeTwilio, hub_keys, staff

LOOPS = {"texts-in", "online-orders", "shipday", "call-recordings", "print-retry"}
PATIENCE = 10.0
"""How long a test waits for a loop to do its first round. Never run out where the loop runs."""


@contextmanager
def loop_named(name: str) -> Iterator[list[threading.Thread]]:
    """The threads of this name that start inside: the list fills as the block ends."""
    before = set(threading.enumerate())
    found: list[threading.Thread] = []
    yield found
    found.extend(thread for thread in threading.enumerate() if thread not in before and thread.name == name)


class Asked:
    """Counts the askings of a stand-in, so that a test can wait for one without looking at the clock."""

    def __init__(self) -> None:
        self._asked = threading.Semaphore(0)

    def ask(self) -> None:
        self._asked.release()

    def once(self) -> bool:
        return self._asked.acquire(timeout=PATIENCE)


class Hearing(Asked):
    """A Twilio that knows no text."""

    def heard(self, since_ms: int) -> list[dict]:
        self.ask()
        return []

    def one(self, sid: str) -> None:
        return None

    def pictures_of(self, sid: str) -> None:
        return None


class Food(FakeFood):
    """A GloriaFood that says when it was asked, and when the hub let go of it."""

    def __init__(self) -> None:
        super().__init__()
        self.rounds = Asked()
        self.closed = 0

    def pop(self) -> list[dict]:
        self.rounds.ask()
        return super().pop()

    def close(self) -> None:
        self.closed += 1


class Pbx(FakePbx):
    def __init__(self) -> None:
        super().__init__()
        self.looks = Asked()

    def ask(self, request: str, *, timeout: float) -> bytes:
        self.looks.ask()
        return super().ask(request, timeout=timeout)


def a_shipday() -> tuple[FakeShipday, Asked]:
    shipday, rounds = FakeShipday(), Asked()
    shipday.on_call = lambda call: rounds.ask()
    return shipday, rounds


# --- each loop by itself -----------------------------------------------------------------------------------------


def test_the_asking_for_texts_ends_in_the_middle_of_its_wait_and_can_begin_again():
    twilio = Hearing()
    listener = Listener(Texts(TextStore()), lambda: twilio)
    with loop_named("texts-in") as first:
        listener.start(tick=3600)
        assert twilio.once()
    listener.stop()
    assert [thread.is_alive() for thread in first] == [False], "an hour to the next look is no reason to stay"
    with loop_named("texts-in") as second:
        listener.start(tick=3600)
    assert len(second) == 1, "started again, it runs again"
    listener.stop()
    assert not second[0].is_alive()


def test_gloriafood_s_minute_ends_in_the_middle_of_its_wait_and_can_begin_again():
    food = Food()
    online = OnlineOrders([food], Inbox())
    with loop_named("online-orders") as first:
        online.start(interval=3600)
        assert food.rounds.once()
    online.stop()
    assert [thread.is_alive() for thread in first] == [False]
    with loop_named("online-orders") as second:
        online.start(interval=3600)
        assert food.rounds.once(), "started again, it asks again"
    online.stop()
    assert [thread.is_alive() for thread in second] == [False]


def test_shipday_s_round_ends_in_the_middle_of_its_wait_and_can_begin_again():
    shipday, rounds = a_shipday()
    board = ShipdayBoard(shipday.source())
    with loop_named("shipday") as first:
        board.start()
        assert rounds.once()
    board.stop()
    assert [thread.is_alive() for thread in first] == [False]
    with loop_named("shipday") as second:
        board.start()
        assert rounds.once(), "started again, it asks again"
    board.stop()
    assert [thread.is_alive() for thread in second] == [False]


def test_the_look_at_the_recordings_ends_in_the_middle_of_its_wait_and_can_begin_again(tmp_path):
    pbx = Pbx()
    recordings = Recordings(RecordingStore(), pbx, cache=tmp_path)
    with loop_named("call-recordings") as first:
        recordings.start(interval=3600)
        assert pbx.looks.once()
    recordings.stop()
    assert [thread.is_alive() for thread in first] == [False]
    recordings.call_ended("1.2")  # nothing to wake: said after the hub stopped looking
    with loop_named("call-recordings") as second:
        recordings.start(interval=3600)
        assert pbx.looks.once(), "started again, it looks again"
    recordings.stop()
    assert [thread.is_alive() for thread in second] == [False]


def test_the_printers_second_chance_is_one_loop_however_often_it_is_started():
    printing = PrintService([])
    with loop_named("print-retry") as loops:
        printing.start_retrying(3600)
        printing.start_retrying(3600)
    assert len(loops) == 1
    printing.stop()
    assert not loops[0].is_alive()


def test_stopping_what_never_ran_does_nothing(tmp_path):
    Listener(Texts(TextStore()), lambda: None).stop()
    OnlineOrders(None, Inbox()).stop()
    ShipdayBoard(None).stop()
    Recordings(RecordingStore(), None, cache=tmp_path).stop()
    PrintService([]).stop()


def test_letting_go_of_gloriafood_and_shipday_closes_what_they_were_asked_through():
    food, closed = Food(), []
    online = OnlineOrders([food], Inbox())
    shipday, _ = a_shipday()
    source = shipday.source()
    source.close = lambda: closed.append("shipday")
    board = ShipdayBoard(source)
    online.close()
    board.close()
    assert (food.closed, closed) == (1, ["shipday"])


# --- the hub ----------------------------------------------------------------------------------------------------


class Serving:
    """A hub that made everything it runs for itself, with a stand-in behind each service it asks."""

    def __init__(self, tmp_path, **handed) -> None:
        self.food = Food()
        self.shipday, self.shipday_rounds = a_shipday()
        self.shipday_closed: list[str] = []
        self.pbx = Pbx()
        self.twilio = FakeTwilio()
        self.atlas, self.lister = Atlas(), Lister()
        (tmp_path / "door").mkdir()
        nowhere = httpx.AsyncClient(transport=httpx.MockTransport(lambda request: httpx.Response(503)))
        self.app: FastAPI = create_app(
            OpStore(),
            staff=staff(),
            menu=MenuService(load_definitions("restaurant")),
            taxes=massachusetts(),
            settings=SettingStore(),
            keys=hub_keys(),
            wayin=WayIn(tmp_path / "door", None, client=nowhere),
            location="China Sky",
            **handed,
        )
        state = self.app.state
        self.rounds = [self.shipday_rounds, self.pbx.looks]
        if "online" not in handed:
            state.online.use(self.food)
            self.rounds.append(self.food.rounds)
        source = self.shipday.source()
        source.close = lambda: self.shipday_closed.append("closed")
        state.shipday.use(source)
        state.recordings = Recordings(RecordingStore(), self.pbx, cache=tmp_path / "kept")
        state.messenger = TwilioMessenger(
            TwilioConfig(ACCOUNT, TOKEN, FROM), transport=self.twilio.transport, background=False
        )
        if "lookups" not in handed:
            state.lookups.use(self.atlas)
        if "suggester" not in handed:
            state.suggester.use(self.lister)

    def serve(self) -> set[str]:
        """The hub serves until every loop has done a round, and is stopped: the loops that ran."""
        before = set(threading.enumerate())
        with TestClient(self.app) as hub:
            assert hub.get("/health").status_code == 200
            assert all(asked.once() for asked in self.rounds)
            self.mine = [t for t in threading.enumerate() if t not in before and t.name in LOOPS]
        return {thread.name for thread in self.mine}

    def left(self) -> list[str]:
        return sorted(thread.name for thread in self.mine if thread.is_alive())


def test_a_hub_that_stops_leaves_none_of_its_loops_running(tmp_path):
    before = set(threading.enumerate())
    hub = Serving(tmp_path)
    retrying = [t for t in threading.enumerate() if t not in before and t.name == "print-retry"]
    assert hub.serve() | {t.name for t in retrying} == LOOPS, "they all ran while it served"
    assert hub.left() == [] and not retrying[0].is_alive()


def test_a_hub_that_stops_closes_the_connections_it_opened_to_the_services_it_asks(tmp_path):
    hub = Serving(tmp_path)
    hub.serve()
    assert (hub.food.closed, hub.shipday_closed) == (1, ["closed"])
    assert (hub.atlas.closed, hub.lister.closed) == (1, 1)


def test_what_a_hub_was_handed_is_stopped_with_it_and_left_open_for_whoever_handed_it_in(tmp_path):
    theirs, food = Atlas(), Food()
    online = OnlineOrders([food], Inbox())
    hub = Serving(tmp_path, lookups=Lookups(theirs), online=online)
    with loop_named("online-orders") as loops:
        online.start(interval=3600)  # whoever handed it in started it
        assert food.rounds.once()
    hub.serve()
    assert [thread.is_alive() for thread in loops] == [False], "nothing runs behind a hub that stopped"
    assert (theirs.closed, food.closed) == (0, 0)


def test_a_hub_that_serves_again_runs_its_loops_again(tmp_path):
    hub = Serving(tmp_path)
    hub.serve()
    assert hub.left() == []
    before = set(threading.enumerate())
    with TestClient(hub.app) as again:
        assert again.get("/health").status_code == 200
        assert all(asked.once() for asked in hub.rounds)
        running = {t.name for t in threading.enumerate() if t not in before and t.name in LOOPS}
    assert running == LOOPS


def test_one_loop_that_will_not_stop_does_not_keep_the_others_running(tmp_path):
    hub = Serving(tmp_path)

    def broken(timeout: float = 2.0) -> None:
        raise RuntimeError("no")

    hub.app.state.text_listener.stop = broken
    hub.serve()
    assert hub.left() == ["texts-in"]
    assert hub.food.closed == 1, "and the hub goes on to close what it holds"
    hub.app.state.text_listener.__class__.stop(hub.app.state.text_listener)
