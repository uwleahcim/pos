"""Audit of 2026-11-29, 4.3: listening to a call, without undoing what the hub learned meanwhile.

The length measured on a recording was written with the whole row as it read before the fetch, over what a
look had written down in between (the stereo file that turned up); a recording that could not be kept left
half a file on the shelf for good; and one recording that was slow to come held up every other."""

from __future__ import annotations

import os
import threading
import time
from pathlib import Path

import pytest

from pos.phones.recordings import PbxError, PgRecordingStore, Recordings, RecordingStore

from .test_recordings import DSN, FakePbx, Hub, at, mp3, mp3_info, own_name, stereo_name

BEGAN = at(18, 30)


class Meanwhile(FakePbx):
    """A PBX that lets a test do something while one recording is on its way."""

    def __init__(self) -> None:
        super().__init__()
        self.on_get: dict[str, object] = {}

    def ask(self, request: str, *, timeout: float) -> bytes:
        word, _, rest = request.partition(" ")
        if word == "get" and rest in self.on_get:
            self.on_get.pop(rest)()  # type: ignore[operator]
        return super().ask(request, timeout=timeout)


def stores() -> list:
    return [
        pytest.param(RecordingStore, id="memory"),
        pytest.param(
            None, id="postgresql", marks=pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run")
        ),
    ]


@pytest.mark.parametrize("made", stores())
def test_what_a_look_wrote_down_while_a_recording_was_on_its_way_is_not_written_over(tmp_path, made):
    if made is None:
        import psycopg

        with psycopg.connect(DSN) as conn:
            conn.execute("DROP TABLE IF EXISTS call_recording, call_recording_cursor, schema_migrations")
        store = PgRecordingStore(DSN)
    else:
        store = made()
    try:
        now = [at(18, 40) / 1000]
        pbx = Meanwhile()
        recordings = Recordings(store, pbx, cache=tmp_path / "kept", clock=lambda: now[0])
        pbx.put(own_name(BEGAN), mp3(95, stereo=False), mtime=BEGAN / 1000 + 95)
        recordings.sweep()
        (call,) = [row.call_id for row in store.for_number("7815551234", 0, at(23), 5)]

        def the_stereo_file_turns_up() -> None:
            pbx.put(stereo_name(BEGAN), mp3(95), mtime=BEGAN / 1000 + 99)
            now[0] += 30
            assert recordings.sweep() == 1

        pbx.on_get[own_name(BEGAN)] = the_stereo_file_turns_up
        assert mp3_info(recordings.audio(call))[1] == 1  # the one that was asked for, with one channel
        row = store.get(call)
        assert row.stereo and row.stereo_path == stereo_name(BEGAN), "what the look found is still written down"
        assert row.seconds == 95 and row.measured == row.size
        assert mp3_info(recordings.audio(call))[1] == 2, "and the next listen plays the stereo file"
    finally:
        if made is None:
            store.close()


def test_a_recording_that_could_not_be_kept_plays_and_leaves_no_half_of_itself_on_the_shelf(tmp_path, monkeypatch):
    h = Hub(tmp_path)
    kept = tmp_path / "kept"
    h.pbx.put(own_name(BEGAN), mp3(20), mtime=BEGAN / 1000 + 20)
    h.order("o1", at(18, 31))
    call = h.calls()["calls"][0]["id"]

    def no_room(self: Path, target: Path) -> Path:
        raise OSError(28, "No space left on device")

    monkeypatch.setattr(Path, "replace", no_room)
    assert h.listen(call).status_code == 200
    assert os.listdir(kept) == []


def test_half_a_recording_left_by_a_hub_that_stopped_goes_off_the_shelf_and_one_being_written_stays(tmp_path):
    h = Hub(tmp_path)
    kept = tmp_path / "kept"
    kept.mkdir()
    old, fresh = kept / "1795713400.7-one-9000.mp3.1a2b3c4d.part", kept / "1795713401.8-one-9000.mp3.5e6f7a8b.part"
    for file in (old, fresh):
        file.write_bytes(b"half")
    stale = time.time() - 2 * 3600
    os.utime(old, (stale, stale))
    h.pbx.put(own_name(BEGAN), mp3(20), mtime=BEGAN / 1000 + 20)
    h.order("o1", at(18, 31))
    h.recordings._clock = time.time  # the hub's own clock runs the shelf, so the test's does here
    assert h.listen(h.calls()["calls"][0]["id"]).status_code == 200
    assert not old.exists() and fresh.exists()


class Slow(FakePbx):
    """A PBX whose first recording does not come until it is let go."""

    def __init__(self, slow: str) -> None:
        super().__init__()
        self.slow = slow
        self.asked_for_it = threading.Event()
        self.let_go = threading.Event()

    def ask(self, request: str, *, timeout: float) -> bytes:
        if request == f"get {self.slow}":
            self.asked_for_it.set()
            self.let_go.wait(20)
        return super().ask(request, timeout=timeout)


def test_one_recording_that_is_slow_to_come_holds_up_no_other_and_is_fetched_once(tmp_path):
    later = at(18, 35)
    pbx = Slow(own_name(BEGAN, serial=1))
    pbx.put(own_name(BEGAN, serial=1), mp3(30), mtime=BEGAN / 1000 + 30)
    pbx.put(own_name(later, serial=2), mp3(40), mtime=later / 1000 + 40)
    store = RecordingStore()
    recordings = Recordings(store, pbx, cache=tmp_path / "kept", clock=lambda: at(18, 40) / 1000)
    recordings.sweep()
    slow, quick = (row.call_id for row in store.for_number("7815551234", 0, at(23), 5))
    heard: dict[str, list] = {"slow": [], "quick": []}

    def listen(to: str, call: str) -> None:
        try:
            heard[to].append(len(recordings.audio(call)))
        except PbxError as err:
            heard[to].append(err.code)

    waiting = [threading.Thread(target=listen, args=("slow", slow), daemon=True) for _ in range(2)]
    try:
        for thread in waiting:
            thread.start()
        assert pbx.asked_for_it.wait(10)
        other = threading.Thread(target=listen, args=("quick", quick), daemon=True)
        other.start()
        other.join(10)
        assert heard["quick"] == [len(mp3(40))], "played while the other was still on its way"
    finally:
        pbx.let_go.set()
    for thread in waiting:
        thread.join(10)
    assert heard["slow"] == [len(mp3(30))] * 2
    assert pbx.asked.count(f"get {pbx.slow}") == 1, "two who listen to one call fetch it once"
