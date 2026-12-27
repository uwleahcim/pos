"""What each order comes to, remembered for as long as its log stays as it was.

A report reads a year of orders, and almost none of them changed since it was last read. `OrderMemo` keeps
what each came to under the exact state of its log, so that the next reading replays only the orders that
changed. It knows nothing of what is remembered: a `Sale` for the sales reports (`pos.orders.sales.SaleMemo`),
a visit for the guest list, a check's dishes for today, the kitchen's times, where a delivery went for the list
of addresses (`pos.addresses`).

It stood in `pos.orders.sales`. It stands by itself so that what only remembers orders need not know the
sales report: the list of addresses did, and through it the map services and the sales imported each other
in a ring (docs/module-map.md).
"""

from __future__ import annotations

import threading
from collections import OrderedDict
from collections.abc import Callable, Iterator, Sequence
from typing import Any

from ..sync.oplog import OrderEntry, OrderState
from ..tax import TaxProfile
from .adjustments import PricingRules


class OrderMemo:
    """What each order comes to (`of`: a `Sale`, a guest's visit), remembered under the exact state of its
    log (the index's `version` and `tip`), so that a second reading replays only the orders that changed.
    All of it is dropped when the taxes or the rules are other objects than it was worked out under; the
    least recently read go first past `keep` orders. The choices on the dishes are the same few on every
    check, so one copy of each is kept for all of them (`_one`). Nothing here can make a reading differ
    from one reckoned afresh: only save it the work."""

    def __init__(self, of: Callable[..., Any], keep: int, at_once: int = 500) -> None:
        self._of = of
        self._keep, self._at_once = keep, at_once
        self._kept: OrderedDict[str, tuple[int, str, Any]] = OrderedDict()
        self._under: tuple[Any, Any] = (None, None)
        self._ones: dict[Any, Any] = {}  # the one copy of each choice, and of each list of choices
        self._lock = threading.Lock()

    def __len__(self) -> int:
        return len(self._kept)

    @property
    def room(self) -> int:
        """How many orders more it takes before the ones read longest ago are let go."""
        return self._keep - len(self._kept)

    def _one(self, thing: Any) -> Any:
        """The one copy kept of this choice or list of choices. A menu has a few thousand of them at most;
        past very many (a menu rewritten again and again) they are let go and gathered afresh."""
        with self._lock:  # `each` works its orders out with the lock let go, several readers at once
            if len(self._ones) > 200_000:
                self._ones = {}
            return self._ones.setdefault(thing, thing)

    def each(
        self,
        entries: Sequence[OrderEntry],
        views: Callable[[Sequence[OrderEntry]], Sequence[OrderState]],
        *,
        taxes: TaxProfile,
        rules: PricingRules | None,
    ) -> Iterator[Any]:
        """What each of these orders comes to: the remembered ones first, then the rest, replayed through
        `views` a few hundred at a time (a quarter of a year is too many to hold replayed all at once). An
        order that comes to nothing (`of` gave None) is left out."""
        missing: list[OrderEntry] = []
        found: list[Any] = []
        with self._lock:
            if self._under[0] is not taxes or self._under[1] is not rules:
                self._kept.clear()
                self._ones = {}
                self._under = (taxes, rules)
            for entry in entries:
                kept = self._kept.get(entry.order_id)
                if kept is None or (kept[0], kept[1]) != (entry.version, entry.tip):
                    missing.append(entry)
                    continue
                self._kept.move_to_end(entry.order_id)
                if kept[2] is not None:
                    found.append(kept[2])
        yield from found
        for start in range(0, len(missing), self._at_once):
            some = missing[start : start + self._at_once]
            fresh = [
                (entry, self._of(state, taxes, rules, self._one))
                for entry, state in zip(some, views(some), strict=True)
            ]
            with self._lock:
                if self._under[0] is taxes and self._under[1] is rules:
                    for entry, came_to in fresh:
                        self._kept[entry.order_id] = (entry.version, entry.tip, came_to)
                        self._kept.move_to_end(entry.order_id)
                    while len(self._kept) > self._keep:
                        self._kept.popitem(last=False)
            yield from (came_to for _, came_to in fresh if came_to is not None)
