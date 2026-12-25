"""Two hosts putting two servers into tonight's turn in the same moment (docs/table-servers.md).

A host's word is written into one setting that holds everybody's: the hub read the setting, put the word
in, and wrote the whole of it back. Two words said in the same moment were both read against the same
setting, both screens were told done, and the one written last dropped the other: a server who was put in
got no table (the shift test of 2026-12-25, ten times in ten).

The test does not wait for chance. It lets the second host's whole call come between the first host's
read of the setting and its write, and goes on once that call is over or waits its turn.
"""

from __future__ import annotations

import threading
from types import TracebackType

from .test_turn import hub, turn, word


class Turnstile:
    """The hub's lock for the turn, which also says when somebody has to wait at it (`waits`)."""

    def __init__(self, waits: threading.Event) -> None:
        self._lock = threading.Lock()
        self._waits = waits

    def __enter__(self) -> None:
        if not self._lock.acquire(blocking=False):
            self._waits.set()
            self._lock.acquire()

    def __exit__(self, kind: type[BaseException] | None, err: BaseException | None, at: TracebackType | None) -> None:
        self._lock.release()

    def locked(self) -> bool:
        return self._lock.locked()


def test_two_hosts_putting_two_servers_in_at_the_same_moment_are_both_heard():
    c, _ = hub()
    state = c.app.state
    moved = threading.Event()  # the second host's call is over, or it waits for the first host's
    state.turning = Turnstile(moved)
    read = state.settings.get
    hosts: list[threading.Thread] = []
    told: dict[str, list[str]] = {}

    def second_host() -> None:
        told["second"] = word(c, "s2", by="s3")
        moved.set()

    def get(key: str, *more, **named):
        found = read(key, *more, **named)
        if key == "turn" and not hosts:
            # the first host's word is about to be put into the setting as it was read: now the second
            # host's whole call comes, before the first one writes
            hosts.append(threading.Thread(target=second_host))
            hosts[0].start()
            assert moved.wait(60), "the second host neither answered nor waited"
        return found

    state.settings.get = get
    told["first"] = word(c, "s1")
    hosts[0].join(60)
    assert not hosts[0].is_alive()
    assert sorted(turn(c)) == ["s1", "s2"]
    assert sorted(told["second"]) == ["s1", "s2"]  # and whoever came second is told of both


def test_a_word_is_read_and_written_as_one_step():
    """From reading who is in the turn until the word is written, the hub holds one lock, and lets it go."""
    c, _ = hub()
    state = c.app.state
    held: list[bool] = []
    put = state.settings.put

    def watched(key: str, value, *more, **named):
        if key == "turn":
            held.append(state.turning.locked())
        return put(key, value, *more, **named)

    state.settings.put = watched
    assert word(c, "s1") == ["s1"]
    assert held == [True]
    assert not state.turning.locked()
