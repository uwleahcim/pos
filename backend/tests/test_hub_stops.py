"""Audit of 2026-11-29, 4.3: a hub that stops, stops.

Five loops ran for as long as the hub's process did, with no way to end one: the asking of Twilio for the
texts that came, GloriaFood's minute, Shipday's round, the look at the PBX's recordings and the printers'
second chance. A hub told to stop left them running into a database it had already let go of, and the
connections to the services it asks stayed open behind it. Each loop now ends when it is told to, in the
middle of its wait, and the hub tells them all as it stops."""

from __future__ import annotations

import asyncio
import inspect
import re
import threading
from collections.abc import Iterator
from contextlib import contextmanager

import httpx
import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.api.feed import ChangeFeed
from pos.identity.photos import TIDY_END
from pos.maps import Lookups
from pos.menu.service import MenuService, load_definitions
from pos.messaging import Message
from pos.online.inbox import Inbox
from pos.online.service import OnlineOrders
from pos.online.wayin import WayIn
from pos.phones.recordings import Recordings, RecordingStore
from pos.printing.jobs import LINES_END
from pos.printing.service import PrintService
from pos.serve import _config
from pos.settings import SettingStore
from pos.shipday.board import ShipdayBoard
from pos.sync.oplog import OpStore
from pos.tax import massachusetts
from pos.texts import Listener, Texts, TextStore
from pos.twilio import TwilioConfig, TwilioMessenger

from .hub.rig import HUB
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


class Held(Food):
    """A GloriaFood that has an order to give and holds its answer until it is told to give it."""

    def __init__(self) -> None:
        super().__init__()
        self.answer = threading.Event()
        self.queue.append({"id": 1})

    def pop(self) -> list[dict]:
        self.rounds.ask()
        self.answer.wait(PATIENCE)
        return FakeFood.pop(self)


class Turn:
    """The online orders' turn (one round at a time), which says when somebody waits for it for a while:
    the hub that is stopping."""

    def __init__(self, turn: object) -> None:
        self._turn = turn
        self.waited_for = threading.Event()

    def acquire(self, blocking: bool = True, timeout: float = -1) -> bool:
        if blocking and timeout >= 0:
            self.waited_for.set()
        return self._turn.acquire(blocking, timeout)

    def release(self) -> None:
        self._turn.release()

    def __enter__(self) -> bool:
        return self._turn.acquire()

    def __exit__(self, *gone: object) -> None:
        self._turn.release()


def test_an_asking_a_person_pressed_for_is_waited_for_like_the_minute_s_own():
    """ "Ask now" asks on the thread of the screen's call, not on the minute's. A hub that is told to stop
    while that asking is with GloriaFood waits for it all the same: what GloriaFood answers is handed over
    once, whoever asked. It was not waited for: the hub was gone three seconds after it was told, and an
    answer that took longer was lost."""
    food = Held()
    inbox = Inbox()
    online = OnlineOrders([food], inbox)
    turn = online._asking = Turn(online._asking)
    pressed: list[dict] = []
    press = threading.Thread(target=lambda: pressed.append(online.ask_now()))
    # GloriaFood answers once the hub that is stopping waits for the turn, and not before
    answers = threading.Thread(target=lambda: (turn.waited_for.wait(PATIENCE), food.answer.set()))
    press.start()
    try:
        assert food.rounds.once(), "the press asks"
        answers.start()
        online.stop(timeout=PATIENCE)
        assert turn.waited_for.is_set(), "the hub stopped without waiting for the asking a person pressed for"
        # the answer was written down before the stop was over
        assert [arrival.ext_id for arrival in inbox.since(0)] == ["1"]
    finally:
        food.answer.set()
        turn.waited_for.set()
        press.join(PATIENCE)
        if answers.ident is not None:
            answers.join(PATIENCE)
    assert pressed and pressed[0]["came"] == 1


def test_a_round_that_was_not_over_in_time_is_waited_for_once_and_not_again_when_gloriafood_is_let_go_of():
    """The hub stops the rounds first (`stop`) and lets go of GloriaFood's connections later (`close`, which
    stops too). The seconds a round under way is given are given once: a second wait of as many would take
    the hub past the time its container is given to stop, and the parts after it would get no orderly end."""
    food = Held()
    online = OnlineOrders([food], Inbox())
    turn = online._asking = Turn(online._asking)
    press = threading.Thread(target=online.ask_now)
    press.start()
    try:
        assert food.rounds.once(), "the press asks"
        online.stop(timeout=0)  # GloriaFood does not answer in the time the stop has for it
        assert turn.waited_for.is_set()
        turn.waited_for.clear()
        online.close()
        assert not turn.waited_for.is_set(), "the round was waited for a second time"
        assert food.closed == 1
    finally:
        food.answer.set()
        press.join(PATIENCE)


def test_gloriafood_s_minute_is_waited_for_as_long_as_the_hub_is_given_to_stop_with_room_to_spare():
    """What GloriaFood is answering as the hub is told to stop is in no other place once it has answered
    (it hands an order over once), so the hub waits for the round it is in as long as it may: the time the
    container is given to stop, less the server's own wait for its connections before, what is waited
    for after it (the papers of the orders that round put on the POS, a text on its way to Twilio, the
    photos' look for what is too old), and five seconds to spare. It waited two. Whoever changes one of
    these is shown the sum."""
    compose = (HUB / "docker-compose.yml").read_text(encoding="utf-8")
    api = compose.split("\n  api:\n", 1)[1].split("\n  pbx:\n", 1)[0]
    (given,) = re.findall(r"^    stop_grace_period: (\d+)s$", api, re.MULTILINE)
    server = _config(None, "127.0.0.1", 0).timeout_graceful_shutdown
    asking = inspect.signature(OnlineOrders.stop).parameters["timeout"].default
    text = inspect.signature(TwilioMessenger.close).parameters["timeout"].default
    spare = 5
    assert (server, LINES_END, text, TIDY_END) == (3, 4, 2, 3)
    assert server + asking + LINES_END + text + TIDY_END + spare == int(given), "the asking gets what is left"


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


# --- review of PR #234: all of it stops, whatever one part does ---------------------------------------------------


class Phones:
    """A PBX watcher that does as it is told when the hub stops."""

    on_call_end = None

    def __init__(self, stopping) -> None:
        self._stopping = stopping

    def start(self) -> None:
        return None

    async def stop(self) -> None:
        self._stopping()


def test_the_three_watchers_are_over_before_anything_else_is_stopped(tmp_path, monkeypatch):
    """They were told to end and not waited for: the hub went on stopping the rest beside them."""
    watchers: list[asyncio.Task] = []
    over: list[list[bool]] = []

    async def watching(app: FastAPI) -> None:
        watchers.append(asyncio.current_task())
        await asyncio.Event().wait()  # for as long as the API runs

    monkeypatch.setattr("pos.api.app.watch_door", watching)
    hub = Serving(tmp_path)
    hub.app.state.watcher = Phones(lambda: over.append([task.done() for task in watchers]))
    hub.serve()
    assert over == [[True]]  # the PBX is the first thing the hub stops


class Looking:
    """A log whose look takes as long as the test says."""

    def __init__(self) -> None:
        self.began, self.may_end, self.over = threading.Event(), threading.Event(), threading.Event()

    def arrivals(self, cursor: int, limit: int = 2000) -> list[tuple[int, str]]:
        self.began.set()
        self.may_end.wait(PATIENCE)
        self.over.set()
        return []


def test_a_feed_told_to_stop_waits_for_the_look_at_the_log_it_is_in_the_middle_of():
    async def scenario() -> None:
        feed, log = ChangeFeed(heartbeat=30.0, every=30.0), Looking()
        feed.follow(log)
        stream = feed.stream({"cursor": 0})
        await anext(stream)  # greeted: somebody listens, and the log is looked at
        assert await asyncio.to_thread(log.began.wait, PATIENCE)
        stopping = asyncio.create_task(feed.stop(timeout=PATIENCE))
        for _ in range(20):
            await asyncio.sleep(0)  # as far as it gets by itself
        assert not stopping.done(), "the look is still asking the database"
        log.may_end.set()
        await asyncio.wait_for(stopping, PATIENCE)
        assert log.over.is_set()
        assert [frame async for frame in stream] == []  # and the stream has ended

    asyncio.run(scenario())


def test_a_feed_that_stopped_does_not_wait_for_a_look_longer_than_it_is_given():
    async def scenario() -> None:
        feed, log = ChangeFeed(heartbeat=30.0, every=30.0), Looking()
        feed.follow(log)
        stream = feed.stream({"cursor": 0})
        await anext(stream)
        assert await asyncio.to_thread(log.began.wait, PATIENCE)
        await asyncio.wait_for(feed.stop(timeout=0.01), PATIENCE)  # a database that does not answer
        assert not log.over.is_set()
        log.may_end.set()
        await stream.aclose()

    asyncio.run(scenario())


def test_a_hub_that_stops_ends_its_feed_before_it_lets_go_of_the_database_and_tells_again_when_it_serves_again(
    tmp_path,
):
    hub = Serving(tmp_path)
    order: list[str] = []
    feed, close = hub.app.state.feed, hub.app.state.close_stores
    real = feed.stop

    async def stop(*args, **kwargs) -> None:
        order.append("the feed")
        await real(*args, **kwargs)

    feed.stop = stop
    hub.app.state.close_stores = lambda: (order.append("the database"), close())[1]
    hub.serve()
    assert order == ["the feed", "the database"] and feed.closing is True
    with TestClient(hub.app) as again:
        assert again.get("/health").status_code == 200
        assert feed.closing is False, "a hub that serves again tells its screens again"


def test_the_papers_of_the_orders_the_last_round_put_on_the_pos_are_waited_for_after_that_round(tmp_path):
    """The loops are told to stop together, and the online orders' round is waited for the longest: what
    GloriaFood answers meanwhile goes on the POS and to the kitchen after the printers' lines were told.
    Its paper was then still coming out as the hub let go of the database, was not written down as
    printed, and came out once more after the start."""
    hub = Serving(tmp_path)
    state = hub.app.state
    order: list[str] = []
    lines_told = threading.Event()
    round_stop, lines_stop, close = state.online.stop, state.printing.lines.stop, state.close_stores

    def the_round(*args, **kwargs) -> None:
        round_stop(*args, **kwargs)
        lines_told.wait(PATIENCE)  # told together: the lines were told while the round was waited for
        order.append("the round is over")

    def the_lines(*args, **kwargs) -> bool:
        order.append("the printers' lines")
        lines_told.set()
        return lines_stop(*args, **kwargs)

    state.online.stop, state.printing.lines.stop = the_round, the_lines
    state.close_stores = lambda: (order.append("the database"), close())[1]
    hub.serve()
    assert order[:3] == ["the printers' lines", "the round is over", "the printers' lines"]
    assert order[-1] == "the database", "and the database is let go of after them all"


class Broken:
    """Something of the hub's that cannot be stopped."""

    on_call_end = None

    def start(self) -> None:
        return None

    async def stop(self) -> None:
        raise RuntimeError("the PBX watcher will not stop")

    async def close(self) -> None:
        raise RuntimeError("it will not close")


def never(*args: object, **kwargs: object) -> None:
    raise RuntimeError("it will not close")


@pytest.mark.parametrize("part", ["the PBX watcher", "the push relay", "the way in", "the texts' line"])
def test_one_part_that_will_not_end_does_not_keep_the_hub_from_stopping_the_rest(tmp_path, part):
    hub = Serving(tmp_path)
    state = hub.app.state
    closed: list[str] = []
    close = state.close_stores
    state.close_stores = lambda: (closed.append("the database"), close())[1]
    if part == "the PBX watcher":
        state.watcher = Broken()
    elif part == "the push relay":
        state.relay.close = Broken().close
    elif part == "the way in":
        state.wayin.close = Broken().close
    else:
        state.messenger.close = never
    hub.serve()  # and stopping raises nothing
    assert hub.left() == [], "the loops are stopped"
    assert (hub.food.closed, hub.shipday_closed) == (1, ["closed"])
    assert (hub.atlas.closed, hub.lister.closed) == (1, 1) and closed == ["the database"]


def test_closing_the_texts_line_waits_for_the_thread_that_works_it():
    took = threading.Event()

    def twilio(request: httpx.Request) -> httpx.Response:
        took.set()
        return httpx.Response(201, json={"sid": "SM" + "a" * 32, "status": "queued"})

    before = set(threading.enumerate())
    messenger = TwilioMessenger(TwilioConfig(ACCOUNT, TOKEN, FROM), transport=httpx.MockTransport(twilio))
    messenger.send(Message("+16175550100", "Your order is ready", "en", "o1", "ready"))
    assert took.wait(PATIENCE)
    workers = [thread for thread in threading.enumerate() if thread not in before and thread.name == "texts"]
    assert len(workers) == 1
    messenger.close()
    assert not workers[0].is_alive(), "closed, with its thread still running into whatever the hub lets go of next"
