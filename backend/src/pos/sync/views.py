"""The orders a hub remembers replayed, so that reading them again costs nothing while nothing changed.

`Views` is what both stores keep (`pos.sync.oplog.OpStore`, `pos.sync.pgstore.PgOpStore`) and hand out
through `view` and `views`. It stood in `pos.sync.oplog`; it stands by itself since the open orders are kept
apart from the others (docs/hub-reliability.md, "Memory").
"""

from __future__ import annotations

import threading
from collections import OrderedDict
from collections.abc import Collection
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from .oplog import OrderEntry, OrderState

CHECK_BYTES, DISH_BYTES = 6_000, 10_000
"""What a remembered order adds to the hub's process, reckoned from above: so much for the check and so much
for each of its dishes, which are most of it (what the menu priced each as). Measured on 2026-12-25: 46 kB
for a check of five dishes rung in with one tap each, 85 kB for a dinner's check of eight with choices,
payments and voids."""

OPEN_BYTES = 512 * 1024 * 1024
"""The most the remembered open checks may weigh by that reckoning: some 9,000 checks of five dishes, a
quarter of the 2 GB a hub's API may take (`POS_API_MEMORY`)."""


class Views:
    """Replayed orders, kept until they change: the screens ask for the open orders every two seconds, and
    an order nobody touched replays to the same thing every time. Each is kept under the (version, tip) it
    was replayed at, and what comes out is shared: read it, never change it (`state` on a store replays a
    fresh one for that).

    The open orders are kept apart from the others and are not counted: every screen reads all of them at
    every change, so one that was let go is replayed again at every asking, for every screen (with `keep`
    for all of them, 3,000 checks nobody closed had 952 replayed at each). They have a ceiling by what they
    weigh instead (`weight`, `open_bytes`); past it the least recently read go first, as they do of the
    others past `keep` orders. An order leaves the open ones when it is replayed as closed or void, and
    when the index says it is no longer open (`still_open`): nobody may ask for it again."""

    def __init__(self, keep: int = 2048, open_bytes: int = OPEN_BYTES) -> None:
        self._keep, self._most = keep, open_bytes
        self._kept: OrderedDict[str, tuple[int, str, OrderState]] = OrderedDict()  # of orders that are not open
        self._open: OrderedDict[str, tuple[int, str, OrderState]] = OrderedDict()
        self._weighs: dict[str, int] = {}  # what each of the open ones was reckoned at
        self._bytes = 0
        self._lock = threading.Lock()

    @staticmethod
    def weight(state: OrderState) -> int:
        """What keeping this order adds to the process, in bytes, reckoned and not measured: walking an
        order to weigh it takes longer than replaying it."""
        return CHECK_BYTES + DISH_BYTES * len(state.lines)

    def __len__(self) -> int:
        return len(self._kept) + len(self._open)

    def get(self, entry: OrderEntry) -> OrderState | None:
        with self._lock:
            among = self._open if entry.order_id in self._open else self._kept
            kept = among.get(entry.order_id)
            if kept is None or (kept[0], kept[1]) != (entry.version, entry.tip):
                return None
            among.move_to_end(entry.order_id)
            return kept[2]

    def put(self, order_id: str, version: int, tip: str, state: OrderState) -> None:
        with self._lock:
            self._kept.pop(order_id, None)
            self._let_go(order_id)
            if state.status != "open":
                self._kept[order_id] = (version, tip, state)
                while len(self._kept) > self._keep:
                    self._kept.popitem(last=False)
                return
            self._open[order_id] = (version, tip, state)
            self._weighs[order_id] = self.weight(state)
            self._bytes += self._weighs[order_id]
            while self._bytes > self._most:
                self._let_go(next(iter(self._open)))

    def still_open(self, order_ids: Collection[str]) -> None:
        """Told which orders are open now: the others are no longer kept among the open ones."""
        with self._lock:
            for order_id in [kept for kept in self._open if kept not in order_ids]:
                self._let_go(order_id)

    def _let_go(self, order_id: str) -> None:
        if self._open.pop(order_id, None) is not None:
            self._bytes -= self._weighs.pop(order_id)
