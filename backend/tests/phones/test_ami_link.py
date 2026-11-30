"""Audit of 2026-11-29, 4.3: the hub's one connection to the PBX stays good, or is known to be gone.

A connection whose far end went away without a word (a tunnel that fell, a PBX that hangs) looked connected
for ever, and no caller's order opened on any screen until the hub was started again. So did one that read
something it could not make sense of. Anything nobody thought of, at any point, ended the watching for good."""

from __future__ import annotations

import asyncio
import socket
import threading

import pytest

from pos.phones.ami import AMIClient
from pos.phones.deskphones import AmiWatcher, Answered, AnsweredCalls
from tests.phones.fake_ami import FakePBX


async def until(check, *, seconds: float = 5.0) -> None:
    for _ in range(int(seconds / 0.01)):
        if check():
            return
        await asyncio.sleep(0.01)
    raise AssertionError("gave up waiting")


class Tracker:
    """All a watcher needs of a tracker, with events a test can send in one line: `Picked` is an extension
    answering an outside call, `Odd` is an event the tracker chokes on."""

    state = None

    def feed(self, packet):
        if packet.get("Event") == "Odd":
            raise ValueError("an event nobody thought of")
        if packet.get("Event") != "Picked":
            return None
        return Answered(packet["Call"], packet["Ext"], "+16175551234", "LINDA CHEN", "+17817296899", NOW_MS)


NOW_MS = 1_730_000_010_500


def kept(links) -> AnsweredCalls:
    """The answers kept for the screens, on a clock that stands still at the moment the calls are answered."""
    return AnsweredCalls(links, clock=lambda: NOW_MS / 1000)


def watching(pbx: FakePBX, calls: AnsweredCalls, **more) -> AmiWatcher:
    more.setdefault("backoff", (0.01, 0.02))
    return AmiWatcher("127.0.0.1", pbx.port, "pos", "s3cret", calls, tracker=Tracker(), **more)  # type: ignore[arg-type]


def pings(pbx: FakePBX) -> int:
    return sum(1 for packet in pbx.received if packet.get("Action") == "Ping")


# --- the connection itself --------------------------------------------------------------------------------------


def test_a_connection_asks_the_system_to_keep_it_alive():
    async def go():
        async with FakePBX() as pbx, AMIClient("127.0.0.1", pbx.port) as client:
            sock = client._writer.get_extra_info("socket")
            assert sock.getsockopt(socket.SOL_SOCKET, socket.SO_KEEPALIVE) != 0

    asyncio.run(go())


def test_a_pbx_that_greets_nobody_keeps_no_socket_of_the_hubs():
    """The watcher tries again every few seconds for as long as it takes: each try must give its socket back."""

    async def go():
        let_go = asyncio.Event()

        async def mute(reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
            await reader.read()  # comes back when the hub's end is closed
            let_go.set()
            writer.close()

        server = await asyncio.start_server(mute, "127.0.0.1", 0)
        try:
            client = AMIClient("127.0.0.1", server.sockets[0].getsockname()[1], timeout=0.05)
            with pytest.raises(TimeoutError):
                await client.connect()
            await asyncio.wait_for(let_go.wait(), 3)
            assert client._writer is None
        finally:
            server.close()

    asyncio.run(go())


class Stuck:
    """A line whose bytes do not leave: the far end reads nothing more."""

    def write(self, data: bytes) -> None:
        pass

    async def drain(self) -> None:
        await asyncio.Event().wait()

    def close(self) -> None:
        pass

    async def wait_closed(self) -> None:
        pass


def test_an_action_whose_bytes_cannot_leave_gives_up_in_its_time_and_leaves_nothing_behind():
    async def go():
        client = AMIClient("pbx", 5038, timeout=0.05)
        client._writer = Stuck()  # type: ignore[assignment]
        async with asyncio.timeout(3) as longest:
            with pytest.raises(TimeoutError):
                await client.send("Ping")
        assert not longest.expired()
        assert client._pending == {}

    asyncio.run(go())


def test_an_action_that_breaks_on_the_way_out_leaves_nothing_behind():
    class Broken(Stuck):
        async def drain(self) -> None:
            raise ConnectionResetError("connection reset by peer")

    async def go():
        client = AMIClient("pbx", 5038, timeout=0.05)
        client._writer = Broken()  # type: ignore[assignment]
        with pytest.raises(ConnectionError):
            await client.send("Ping")
        assert client._pending == {}

    asyncio.run(go())


def test_an_action_on_a_connection_known_to_be_over_fails_at_once():
    """Not after its time limit: the goodbye of a connection that ended is such an action, and the watcher
    would wait that long before every new try."""

    async def go():
        async with FakePBX() as pbx:
            client = AMIClient("127.0.0.1", pbx.port, timeout=4.0)
            await client.connect()
            try:
                await pbx.raw(b"Event: Long\r\nValue: " + b"x" * 200_000 + b"\r\n\r\n")
                async with asyncio.timeout(2) as longest:
                    async for _ in client.events():
                        pass  # ends: nothing more will be read
                    with pytest.raises(ConnectionError):
                        await client.send("Ping")
                    await client.close()
                assert not longest.expired()
            finally:
                await client.close()

    asyncio.run(go())


def test_closing_a_connection_that_is_broken_still_lets_go_of_it():
    """The goodbye fails in a way nobody listed (no route to the host): the reader behind the connection is
    stopped and the socket closed all the same, or every reconnect would leave one of each behind."""

    async def go():
        async with FakePBX() as pbx:
            client = AMIClient("127.0.0.1", pbx.port, timeout=1.0)
            await client.connect()
            real, reading = client._writer, client._pump_task

            class NoRoute:
                def write(self, data: bytes) -> None:
                    raise OSError(113, "No route to host")

                def __getattr__(self, name: str):
                    return getattr(real, name)

            client._writer = NoRoute()  # type: ignore[assignment]
            await client.close()
            assert client._writer is None
            assert reading.done() and real.is_closing()
            await client.close()  # and closing twice is closing once

    asyncio.run(go())


# --- a PBX that is there, a PBX that is not ---------------------------------------------------------------------


def test_a_quiet_pbx_is_asked_whether_it_is_still_there_and_the_link_stays():
    calls = kept(lambda: {"200": "tab1"})

    async def go():
        async with FakePBX() as pbx:
            watcher = watching(pbx, calls, quiet=0.02)
            watcher.start()
            try:
                await until(lambda: pings(pbx) >= 3)
                status = watcher.status()
                assert status["connected"] and status["connections"] == 1
                await pbx.emit(Event="Picked", Ext="200", Call="c1")
                await until(lambda: calls.for_device("tab1"))
            finally:
                await watcher.stop()

    asyncio.run(go())


def test_a_pbx_that_stopped_answering_is_taken_for_gone_and_tried_again():
    calls = kept(lambda: {"200": "tab1"})

    async def go():
        async with FakePBX() as pbx:
            watcher = watching(pbx, calls, quiet=0.02, timeout=0.05)
            watcher.start()
            try:
                await until(lambda: watcher.status()["connected"])
                pbx.silent = True  # still there on the wire, and says nothing more
                await until(lambda: not watcher.status()["connected"])
                assert pings(pbx) >= 1 and "PBX" in watcher.status()["last_error"]
                pbx.silent = False
                await until(lambda: watcher.status()["connected"] and watcher.status()["connections"] >= 2)
                await pbx.emit(Event="Picked", Ext="200", Call="c1")
                await until(lambda: calls.for_device("tab1"))
            finally:
                await watcher.stop()

    asyncio.run(go())


def test_something_that_cannot_be_read_ends_the_connection_and_the_watcher_comes_back():
    """A line longer than a reader takes: the reader behind the connection stopped without a word, and the
    watcher went on waiting for events that could not come."""
    calls = kept(lambda: {"200": "tab1"})

    async def go():
        async with FakePBX() as pbx:
            watcher = watching(pbx, calls)
            watcher.start()
            try:
                await until(lambda: watcher.status()["connected"])
                await pbx.raw(b"Event: Long\r\nValue: " + b"x" * 200_000 + b"\r\n\r\n")
                await until(lambda: watcher.status()["connections"] >= 2 and watcher.status()["connected"])
                await pbx.emit(Event="Picked", Ext="200", Call="c1")
                await until(lambda: calls.for_device("tab1"))
            finally:
                await watcher.stop()

    asyncio.run(go())


# --- what nobody thought of -------------------------------------------------------------------------------------


def test_links_that_cannot_be_read_do_not_end_the_watching():
    """The database is away at the moment a phone is picked up: that answer reaches no screen, the next does."""
    asked: list[bool] = []
    away = [True]

    def links():
        asked.append(away[0])
        if away[0]:
            raise RuntimeError("the database went away")
        return {"200": "tab1"}

    calls = kept(links)

    async def go():
        async with FakePBX() as pbx:
            watcher = watching(pbx, calls)
            watcher.start()
            try:
                await until(lambda: watcher.status()["connected"])
                await pbx.emit(Event="Picked", Ext="200", Call="c1")
                await until(lambda: asked)
                away[0] = False
                await pbx.emit(Event="Picked", Ext="200", Call="c2")
                await until(lambda: calls.for_device("tab1"))
                assert [pop["id"] for pop in calls.for_device("tab1")] == ["c2:200"]
                assert watcher.status()["connections"] == 1  # and the link was not dropped for it
            finally:
                await watcher.stop()

    asyncio.run(go())


def test_an_event_the_hub_chokes_on_is_passed_over_and_the_link_stays():
    calls = kept(lambda: {"200": "tab1"})

    async def go():
        async with FakePBX() as pbx:
            watcher = watching(pbx, calls)
            watcher.start()
            try:
                await until(lambda: watcher.status()["connected"])
                await pbx.emit(Event="Odd")
                await pbx.emit(Event="Picked", Ext="200", Call="c1")
                await until(lambda: calls.for_device("tab1"))
                assert watcher.status()["connections"] == 1
            finally:
                await watcher.stop()

    asyncio.run(go())


def test_anything_unexpected_on_the_link_is_tried_again_after_a_pause():
    """What is told the moment the link is up (the push relay's marks) fails in a way nobody listed."""
    calls = kept(lambda: {"200": "tab1"})

    class Relay:
        def __init__(self) -> None:
            self.times = 0

        async def connected(self, client) -> None:
            self.times += 1
            if self.times == 1:
                raise RuntimeError("something nobody thought of")

        def feed(self, packet, tracker) -> None:
            pass

        def pop(self, pop) -> None:
            pass

        def disconnected(self) -> None:
            pass

    async def go():
        async with FakePBX() as pbx:
            relay = Relay()
            watcher = watching(pbx, calls, relay=relay)
            watcher.start()
            try:
                await until(lambda: relay.times >= 2 and watcher.status()["connected"])
                assert watcher.status()["last_error"] == "RuntimeError"  # the kind of it, never its words
                await pbx.emit(Event="Picked", Ext="200", Call="c1")
                await until(lambda: calls.for_device("tab1"))
            finally:
                await watcher.stop()

    asyncio.run(go())


def test_the_links_are_not_read_on_the_servers_loop():
    """They are a setting, and a setting is in the database: a slow database must not hold up every screen."""
    read_on: list[threading.Thread] = []

    def links():
        read_on.append(threading.current_thread())
        return {"200": "tab1"}

    calls = kept(links)

    async def go():
        async with FakePBX() as pbx:
            watcher = watching(pbx, calls)
            watcher.start()
            try:
                await until(lambda: watcher.status()["connected"])
                await pbx.emit(Event="Picked", Ext="200", Call="c1")
                await until(lambda: calls.for_device("tab1"))
            finally:
                await watcher.stop()
        return threading.current_thread()

    loop_thread = asyncio.run(go())
    assert read_on and loop_thread not in read_on
