"""Wrong PINs, counted three ways (docs/staff.md, "Wrong PINs").

A PIN is four digits, so what keeps it is how few guesses anybody gets. The hub counts a wrong PIN against

- the **device** that says its name: five within a minute lock that pad for a minute, and a right PIN from
  it starts it again. A device's name is whatever the caller sends, so on its own this stops a person at a
  screen and nobody else: a new name every four tries would walk through all ten thousand PINs;
- the **address** the call came from, which the caller does not choose: twenty within ten minutes lock every
  pad at that address for a minute, then two, four, eight and fifteen. A right PIN does not start it again,
  or four guesses and one's own PIN would go on for ever;
- **everybody** together, for whoever has many addresses: forty within ten minutes lock every pad of the
  location for half a minute, then one, two, four, eight and ten.

A badge's number is counted the same three ways, in counts of its own (`trying(..., of="tag")`): it is
whatever a caller sends, and no secret.

A lock that doubles goes back to its shortest once an hour passed without another. A try is counted as it
*starts*: tries sent at the same moment cannot all be weighed before the first of them counts. What is kept
is small and forgotten once it says nothing: a name or an address that went quiet is dropped.

Where the hub sees one address for every screen (Docker Desktop, a proxy in front of it), the address is the
whole restaurant, and twenty wrong PINs in ten minutes lock all of it for a minute: the hub's own image
publishes its port, which does not do that (infra/hub/docker-compose.yml)."""

from __future__ import annotations

import hashlib
import threading
from collections.abc import Callable
from dataclasses import dataclass, field
from types import TracebackType


@dataclass(frozen=True)
class Limit:
    """So many wrong `tries` within `window` seconds lock for `lock` seconds, and each lock after the first
    for twice as long as the one before, up to `longest`. `forgiving`: a right PIN starts the count again."""

    tries: int
    window: float
    lock: float
    longest: float
    forgiving: bool = False


DEVICE = Limit(5, 60.0, 60.0, 60.0, forgiving=True)
ADDRESS = Limit(20, 600.0, 60.0, 900.0)
EVERYONE = Limit(40, 600.0, 30.0, 600.0)

FORGET_SECONDS = 3600.0
"""A lock's doubling is forgotten once this long passed after it ended with no other."""

BUSY_SECONDS = 1.0
"""What a try is told to wait when as many as may miss are being weighed at this moment."""

SWEEP_SECONDS = 60.0
NAME_MAX = 64
DOUBLINGS_MOST = 30
"""No lock is doubled more often than this in the sum. Every limit's longest lock is reached within a few
doublings; without an end, the thousandth lock in a row would be two to the thousandth seconds, which is
no number a clock holds (the sum raised, with the try half counted)."""


class Locked(Exception):
    def __init__(self, seconds_left: float) -> None:
        super().__init__(f"locked for {seconds_left:.0f} s")
        self.seconds_left = seconds_left


@dataclass
class _Count:
    limit: Limit
    misses: list[float] = field(default_factory=list)  # when, within the window
    weighing: int = 0  # tries that started and have not answered yet
    until: float = 0.0  # locked until then
    locks: int = 0  # how many in a row, for the doubling

    def quiet(self, now: float) -> bool:
        """Whether it says nothing any more: nothing being weighed, no miss within the window, no lock, and
        no doubling left to remember."""
        if self.weighing or (self.misses and now - self.misses[-1] < self.limit.window):
            return False
        return self.until <= now and (not self.locks or now - self.until >= FORGET_SECONDS)


class Misses:
    """The wrong PINs of one hub, by device, by address and for everybody. Safe to call from many threads."""

    def __init__(self, clock: Callable[[], float]) -> None:
        self._clock = clock
        self._lock = threading.Lock()
        self._counts: dict[str, _Count] = {}
        self._swept = clock()

    def __len__(self) -> int:
        return len(self._counts)

    def keys(self) -> list[str]:
        """What the counts are kept under: for the tests and for a look from a shell."""
        with self._lock:
            return list(self._counts)

    def trying(self, device: str, address: str | None = None, *, of: str = "") -> Attempt:
        """One try at a PIN, to be used as `with`: entering raises `Locked` when the device, the address or
        everybody is locked, and otherwise counts the try as started. Inside, say `missed()` or `right()`;
        saying neither (the check blew up) counts nothing.

        `of` names something else a caller could guess (`tag`: a badge's number): counted the same three
        ways with the same numbers, and by itself. Wrong badges lock badges and wrong PINs lock PINs, so
        whoever locks the one for everybody has not locked the staff out of the other."""
        kind = f"{of}:" if of else ""
        named = [(f"{kind}device:{_short(device)}", DEVICE), (f"{kind}everybody", EVERYONE)]
        if address:
            named.insert(1, (f"{kind}address:{_short(address)}", ADDRESS))
        return Attempt(self, named)

    # --- for Attempt ---------------------------------------------------------------------------------------

    def _start(self, named: list[tuple[str, Limit]]) -> None:
        with self._lock:
            now = self._clock()
            self._sweep(now)
            wait = 0.0
            for key, limit in named:
                count = self._counts.get(key)
                if count is None:
                    continue
                count.misses = [t for t in count.misses if now - t < limit.window]
                if count.until > now:
                    wait = max(wait, count.until - now)
                elif len(count.misses) + count.weighing >= limit.tries:
                    wait = max(wait, BUSY_SECONDS)
            if wait:
                raise Locked(wait)
            for key, limit in named:
                self._counts.setdefault(key, _Count(limit)).weighing += 1

    def _end(self, named: list[tuple[str, Limit]], outcome: str | None) -> None:
        with self._lock:
            now = self._clock()
            for key, limit in named:
                count = self._counts.setdefault(key, _Count(limit))
                count.weighing = max(0, count.weighing - 1)
                if outcome == "right" and limit.forgiving:
                    count.misses.clear()
                if outcome != "missed":
                    continue
                count.misses = [t for t in count.misses if now - t < limit.window]
                count.misses.append(now)
                if len(count.misses) >= limit.tries:
                    if count.locks and now - count.until >= FORGET_SECONDS:
                        count.locks = 0
                    count.until = now + min(limit.lock * 2 ** min(count.locks, DOUBLINGS_MOST), limit.longest)
                    count.locks += 1
                    count.misses.clear()

    def _sweep(self, now: float) -> None:
        if now - self._swept < SWEEP_SECONDS:
            return
        self._swept = now
        for key in [key for key, count in self._counts.items() if count.quiet(now)]:
            del self._counts[key]


class Attempt:
    """One try at a PIN (`Misses.trying`)."""

    def __init__(self, misses: Misses, named: list[tuple[str, Limit]]) -> None:
        self._misses = misses
        self._named = named
        self._outcome: str | None = None

    def missed(self) -> None:
        self._outcome = "missed"

    def right(self) -> None:
        self._outcome = "right"

    def __enter__(self) -> Attempt:
        self._misses._start(self._named)
        return self

    def __exit__(self, kind: type[BaseException] | None, err: BaseException | None, tb: TracebackType | None) -> None:
        self._misses._end(self._named, self._outcome if err is None else None)


def _short(name: str) -> str:
    """A name as a key of bounded size: itself when short, and its digest when not."""
    if len(name) <= NAME_MAX:
        return name
    return "#" + hashlib.sha256(name.encode("utf-8", "surrogatepass")).hexdigest()
