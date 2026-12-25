"""Two screens giving one check a discount in the same moment (docs/discounts.md, "On").

A second discount over the whole check is refused unless both reasons stack. The hub reads the check, judges
the discount against what is on it, and stores it: two screens that asked in the same moment both read a
check with no discount, and both were stored. On the shift test of 2026-12-25 twenty screens gave one
check its 10% loyalty reward nineteen times over.

The test does not wait for chance. It lets the second screen's whole call come between the first screen's
judging and its storing, which is the moment that went wrong, and goes on once that call is either over or
waiting its turn.
"""

from __future__ import annotations

import threading
from types import TracebackType

from fastapi.testclient import TestClient

from .test_adjustments import client, payload, tea_and_duck

LOYALTY = {"reason": "loyalty", "kind": "percent", "value": "10"}


def give(c: TestClient, op_id: str, discount_id: str, at: int) -> dict:
    """One screen gives the whole check its loyalty reward."""
    return c.post("/orders/o1/ops", json=[payload(op_id, "discount", at, discount_id=discount_id, **LOYALTY)]).json()


def on_check(c: TestClient) -> list[str]:
    return sorted(c.get("/orders/o1").json()["discounts"])


class Turnstile:
    """The hub's lock for discounts, which also says when somebody has to wait at it (`waits`)."""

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


def test_two_screens_giving_the_same_discount_in_the_same_moment_give_it_once():
    c = client()
    state = c.app.state
    tea_and_duck(c)
    moved = threading.Event()  # the second screen's call is over, or it waits for the first screen's
    state.adjusting = Turnstile(moved)
    judge = state.pricing.problems
    answers: dict[str, dict] = {}
    screens: list[threading.Thread] = []

    def second_screen() -> None:
        answers["second"] = give(c, "e", "D2", 4)
        moved.set()

    def judged(kind, data, **more):
        if not screens:
            # the first screen's discount is being judged against the check as it read it: now the second
            # screen's whole call comes, before the first one is stored (its own judging passes straight on)
            screens.append(threading.Thread(target=second_screen))
            screens[0].start()
            assert moved.wait(60), "the second screen neither answered nor waited"
        return judge(kind, data, **more)

    state.pricing.problems = judged
    answers["first"] = give(c, "d", "D1", 3)
    screens[0].join(60)
    assert not screens[0].is_alive()
    refused = [
        problem["code"] for answer in answers.values() for entry in answer["refused"] for problem in entry["problems"]
    ]
    assert len(on_check(c)) == 1, on_check(c)
    assert refused == ["no_stacking"]
    assert c.get("/orders/o1/check").json()["discount_total"] == "3.00"  # 10% of 30.00, once


def test_a_discount_is_judged_and_stored_as_one_step():
    """From judging a discount or a charge until the store has it, the hub holds one lock, and lets it go
    after one that was stored and after one that was refused. A dish rung in does not wait for it."""
    c = client()
    state = c.app.state
    held: list[bool] = []
    append = state.store.append

    def watched(ops, **more):
        held.append(state.adjusting.locked())
        return append(ops, **more)

    state.store.append = watched
    tea_and_duck(c)
    assert held and not any(held)  # the check and its dishes did not wait for it
    assert give(c, "d", "D1", 3)["refused"] == []
    assert held[-1] is True
    assert not state.adjusting.locked()
    assert give(c, "e", "D2", 4)["refused"][0]["problems"][0]["code"] == "no_stacking"
    assert not state.adjusting.locked()
    charge = payload("f", "charge", 5, charge_id="C1", code="auto_gratuity")
    assert c.post("/orders/o1/ops", json=[charge]).json()["refused"] == []
    assert held[-1] is True
