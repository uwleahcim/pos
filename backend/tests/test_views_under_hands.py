"""Review of PR #234: an order replayed by the store in memory while another screen adds to it.

`OpStore.views` replays an order that changed since it was last read and keeps the replay under the order's
newest arrival. It read the operations, replayed them, and only then read which arrival was the newest: an
operation that landed in between was not in the replay and was the stamp it was kept under, so the store
went on handing out the order without it until the order changed again. (The hubs' store, in PostgreSQL,
reads both in one query.)"""

from __future__ import annotations

import threading

from pos.sync import oplog
from pos.sync.oplog import OpStore

from .conftest import T0, make_op


def line(order_id: str, line_id: str, at: int):
    return make_op("add_line", order_id, at, line_id=line_id, item="Tea", qty=1)


def test_an_order_added_to_while_it_is_replayed_is_not_kept_without_what_was_added(monkeypatch):
    store = OpStore(physical=lambda: T0 + 60_000)
    store.append([make_op("create", "o1", 0, table="5"), line("o1", "L1", 1)])
    listed = store.entry("o1")  # a screen's list of the orders, made a moment ago
    store.append([line("o1", "L2", 2)])  # the order has changed since,
    store.entry("o1")  # and somebody read it: what is kept of it is newer than the list this screen holds
    real, raced = oplog.replay, []

    def another_screen_adds_a_line() -> None:
        store.append([line("o1", "L3", 3)])
        store.entry("o1")  # and reads the order, as the feed makes every screen do

    def replay_meanwhile(ops, order_id):
        state = real(ops, order_id)
        if not raced:
            raced.append(True)
            other = threading.Thread(target=another_screen_adds_a_line)
            other.start()
            other.join(10)
            assert not other.is_alive()  # a reader that replays holds nobody up
        return state

    monkeypatch.setattr(oplog, "replay", replay_meanwhile)
    assert sorted(store.views([listed])[0].lines) == ["L1", "L2"]  # the order as it was read
    monkeypatch.setattr(oplog, "replay", real)
    now = store.view("o1")
    assert now is not None and sorted(now.lines) == ["L1", "L2", "L3"]
