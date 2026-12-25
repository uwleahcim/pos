"""The sales of a span are worked out once for the screens that ask together.

What each check comes to is remembered in memory only (`pos.orders.sales.SaleMemo`), so the first reading of
a long span after the hub started replays every check of it: a quarter beside the days before it is some
45,000 checks, half a minute of one core on a small hub. Every screen that asked meanwhile (a second manager,
the same screen asking again because it heard nothing) started the same work beside the first, and all of
them shared the one core: twenty at once were answered after six and a half minutes (audit of 2026-12-24,
part 2, finding 6).

Now one works for each thing asked for, and those who ask while it works wait for its answer
(`pos.api.sales.OneWorking`). An answer is never given to somebody who found the checks standing otherwise
than the one who worked it out did, and nothing is kept once it is done: docs/sales-report.md, "Asked by
several at once"."""

from __future__ import annotations

import copy
import threading
from collections.abc import Callable
from typing import Any

import pytest

from pos.api import sales as sales_module
from pos.api.sales import OneWorking, Standing
from pos.sync.oplog import OrderEntry

from .test_day import BEER, at, evening
from .test_sales import week_before

WAIT = 10  # seconds a test waits for what has to happen; far more than it takes


class Asking:
    """Callers of `OneWorking.once` on threads of their own, and what each got."""

    def __init__(self, working: OneWorking) -> None:
        self.working = working
        self.got: dict[str, Any] = {}
        self.threads: dict[str, threading.Thread] = {}

    def ask(self, who: str, asked_for: Any, read: Callable[[], Any], make: Callable[[Any], Any]) -> None:
        def asked() -> None:
            try:
                self.got[who] = self.working.once(asked_for, read, make)
            except Exception as err:
                self.got[who] = err

        self.threads[who] = threading.Thread(target=asked, daemon=True)  # a test that fails ends all the same
        self.threads[who].start()

    def done(self) -> dict[str, Any]:
        for thread in self.threads.values():
            thread.join(WAIT)
            assert not thread.is_alive()
        return self.got


class Slow:
    """Work that says when it began and ends when the test says so. `made` is what it was made of, each time."""

    def __init__(self, fails: bool = False) -> None:
        self.began, self.finish = threading.Event(), threading.Event()
        self.made: list[Any] = []
        self.fails = fails

    def __call__(self, of: Any) -> str:
        self.made.append(of)
        self.began.set()
        assert self.finish.wait(WAIT)
        if self.fails:
            raise LookupError("the database went away")
        return f"of {of}"


def said(what: Any, when: threading.Event) -> Callable[[], Any]:
    """A reading that finds `what` and says that it was taken."""

    def read() -> Any:
        when.set()
        return what

    return read


# One working for each thing asked for ----------------------------------------------------------------------


def test_those_who_ask_while_it_is_worked_out_wait_for_the_one_working_and_take_its_answer():
    working, slow = OneWorking(), Slow()
    asking, second_read = Asking(working), threading.Event()
    asking.ask("first", "the quarter", lambda: "the checks", slow)
    assert slow.began.wait(WAIT)
    asking.ask("second", "the quarter", said("the checks", second_read), slow)
    assert second_read.wait(WAIT)  # the second has found the first working, and how the checks stand
    slow.finish.set()
    assert asking.done() == {"first": "of the checks", "second": "of the checks"}
    assert slow.made == ["the checks"]  # worked out once
    assert len(working) == 0


def test_nothing_is_kept_once_it_is_done_and_nothing_is_held():
    """What each check comes to is remembered already (`SaleMemo`); an answer kept here would be one more
    thing that could go stale. And the one who worked it out holds nothing while the answer travels."""
    working, made = OneWorking(), []

    def make(of: str) -> str:
        made.append(of)
        assert len(working) == 1  # in work now
        return f"of {of}"

    assert working.once("the quarter", lambda: "the checks", make) == "of the checks"
    assert len(working) == 0
    assert working.once("the quarter", lambda: "the checks", make) == "of the checks"
    assert made == ["the checks", "the checks"]


def test_one_who_found_the_checks_standing_otherwise_waits_and_works_out_its_own():
    """A check was rung, paid or changed after the one working read them: its answer does not have it, and
    whoever asks after that is not given it. Nor does the later one start the long work beside the first:
    it waits, and then finds nearly every check remembered."""
    working, slow = OneWorking(), Slow()
    asking, later_read = Asking(working), threading.Event()
    asking.ask("first", "the quarter", lambda: "the checks", slow)
    assert slow.began.wait(WAIT)
    asking.ask("later", "the quarter", said("the checks and one more", later_read), lambda of: f"of {of}, by the later")
    assert later_read.wait(WAIT)
    asking.threads["later"].join(0.3)  # given the time to go wrong: to work beside the first, or to take its answer
    assert asking.threads["later"].is_alive() and "later" not in asking.got
    slow.finish.set()
    assert asking.done() == {"first": "of the checks", "later": "of the checks and one more, by the later"}
    assert len(working) == 0


def test_what_went_wrong_for_the_one_working_reaches_everyone_who_waited_and_is_not_kept():
    working, slow = OneWorking(), Slow(fails=True)
    asking, second_read = Asking(working), threading.Event()
    asking.ask("first", "the quarter", lambda: "the checks", slow)
    assert slow.began.wait(WAIT)
    asking.ask("second", "the quarter", said("the checks", second_read), slow)
    assert second_read.wait(WAIT)
    slow.finish.set()
    got = asking.done()
    assert isinstance(got["first"], LookupError) and got["second"] is got["first"]
    assert slow.made == ["the checks"]  # the second did not try the same again behind the first
    assert len(working) == 0
    assert working.once("the quarter", lambda: "the checks", lambda of: f"of {of}") == "of the checks"


def test_checks_that_could_not_be_read_hold_nobody_up():
    working = OneWorking()

    def unread() -> str:
        raise LookupError("the database went away")

    with pytest.raises(LookupError):
        working.once("the quarter", unread, lambda of: "never")
    assert len(working) == 0
    assert working.once("the quarter", lambda: "the checks", lambda of: f"of {of}") == "of the checks"


def test_something_else_that_was_asked_for_is_worked_out_beside_it():
    """One working for each thing asked for: another span, or the dishes of the same span, waits for nobody."""
    working, slow = OneWorking(), Slow()
    asking = Asking(working)
    asking.ask("first", "the quarter", lambda: "the checks", slow)
    assert slow.began.wait(WAIT)
    assert working.once("last week", lambda: "the checks", lambda of: f"last week's, of {of}") == (
        "last week's, of the checks"
    )
    slow.finish.set()
    assert asking.done() == {"first": "of the checks"}


def test_two_readings_are_the_same_when_every_check_and_all_else_the_answer_is_made_of_stand_the_same():
    """How the memo tells that a check changed (its `version` and `tip` in the index) and that the taxes or
    the rules did (other objects): the same here, with the menu and what the settings said."""
    taxes, rules, menu = object(), object(), object()

    def entry(order_id: str, version: int, tip: str, status: str = "open") -> OrderEntry:
        return OrderEntry(order_id=order_id, status=status, first_ms=1, last_ms=2, version=version, tip=tip)

    checks = [entry("a", 1, "a-1"), entry("b", 7, "b-3")]
    found = Standing(checks, (taxes, rules, menu), (30, {}))
    assert found == Standing(list(checks), (taxes, rules, menu), (30, {}))
    assert found != Standing([entry("a", 1, "a-1"), entry("b", 8, "b-4")], (taxes, rules, menu), (30, {}))  # changed
    assert found != Standing([entry("a", 1, "a-1"), entry("b", 8, "b-3")], (taxes, rules, menu), (30, {}))
    assert found != Standing([entry("a", 1, "a-1"), entry("b", 7, "b-9")], (taxes, rules, menu), (30, {}))  # rewound
    assert found != Standing([*checks, entry("c", 9, "c-1")], (taxes, rules, menu), (30, {}))  # one more
    assert found != Standing(checks[:1], (taxes, rules, menu), (30, {}))
    assert found != Standing(checks, (object(), rules, menu), (30, {}))  # other taxes
    assert found != Standing(checks, (taxes, object(), menu), (30, {}))  # other rules
    assert found != Standing(checks, (taxes, rules, object()), (30, {}))  # the menu was saved
    assert found != Standing(checks, (taxes, rules, menu), (28, {}))  # a setting it reads


# The hub: every reading of what was sold --------------------------------------------------------------------

ASKED = {
    "/reports/sales": {"from": "2026-11-09", "to": "2026-11-17"},
    "/reports/sales/sheet": {"from": "2026-11-09", "to": "2026-11-17"},
    "/reports/dishes": {"from": "2026-11-09", "to": "2026-11-17"},
    "/reports/dishes/weeks": {},
    "/reports/suggestions": {"from": "2026-11-09", "to": "2026-11-17"},
}


class Held:
    """A hub whose replaying of checks the test holds up, as a quarter of them would: `replays` counts the
    times checks were replayed, `looks` the times the index was read (twice by each caller)."""

    def __init__(self, monkeypatch: pytest.MonkeyPatch) -> None:
        self.h = week_before(evening())
        self.auth = self.h.manager()
        self.replays, self.looks = 0, 0
        self.replaying, self.go = threading.Event(), threading.Event()
        self.counting = threading.Lock()
        store, views, index = self.h.store, self.h.store.views, self.h.store.index

        def held(entries: Any) -> Any:
            with self.counting:
                self.replays += 1
                first = self.replays == 1
            if first:  # the long work of whoever asked first; what the hub replays besides goes through
                self.replaying.set()
                assert self.go.wait(WAIT)
            return views(entries)

        def looked(**asked: Any) -> Any:
            found = index(**asked)
            with self.counting:
                self.looks += 1
            return found

        monkeypatch.setattr(store, "views", held)
        monkeypatch.setattr(store, "index", looked)
        self.answers: dict[str, Any] = {}
        self.threads: list[threading.Thread] = []

    def ask(self, who: str, path: str, **other: str) -> None:
        def asked() -> None:
            self.answers[who] = self.h.c.get(path, params=other or ASKED[path], headers=self.auth)

        self.threads.append(threading.Thread(target=asked, daemon=True))
        self.threads[-1].start()

    def looked(self, times: int) -> bool:
        """Waits until the index was read `times` times in all."""
        deadline = threading.Event()
        for _ in range(WAIT * 200):
            if self.looks >= times:
                return True
            deadline.wait(0.005)
        return False

    def done(self) -> dict[str, Any]:
        self.go.set()
        for thread in self.threads:
            thread.join(WAIT)
            assert not thread.is_alive()
        assert all(answer.status_code == 200 for answer in self.answers.values()), self.answers
        return {who: answer.json() for who, answer in self.answers.items()}


@pytest.mark.parametrize("path", ASKED)
def test_screens_that_ask_together_get_the_one_answer_and_the_checks_are_replayed_once(
    monkeypatch: pytest.MonkeyPatch, path: str
):
    hub = Held(monkeypatch)
    hub.ask("first", path)
    assert hub.replaying.wait(WAIT)
    hub.ask("second", path)
    hub.ask("third", path)
    assert hub.looked(6)  # each has found the first working, and how the checks stand
    got = hub.done()
    assert got["first"] == got["second"] == got["third"]
    assert hub.replays == 1  # and not once more by each of the other two


OTHERS = {
    "the dishes of the days the sales are read of": (("/reports/sales", {}), ("/reports/dishes", {})),
    "the suggestions of the days the sheet is read of": (("/reports/sales/sheet", {}), ("/reports/suggestions", {})),
    # the day before had no check: the very same checks are read, and the answer is of other days all the same
    "the sales of other days": (("/reports/sales", {}), ("/reports/sales", {"from": "2026-11-08"})),
    "the sheet of other days": (("/reports/sales/sheet", {}), ("/reports/sales/sheet", {"from": "2026-11-08"})),
    "the dishes of other days": (("/reports/dishes", {}), ("/reports/dishes", {"from": "2026-11-08"})),
    "the suggestions of other days": (("/reports/suggestions", {}), ("/reports/suggestions", {"from": "2026-11-08"})),
    "the weeks of one dish": (("/reports/dishes/weeks", {}), ("/reports/dishes/weeks", {"dish": "WINGS"})),
}


@pytest.mark.parametrize("which", OTHERS)
def test_something_else_read_of_the_same_checks_is_its_own_answer(monkeypatch: pytest.MonkeyPatch, which: str):
    """What is asked for is which reading it is and of which days or dish. Two that differ in any of it are
    two things: neither is handed the other's answer, though both are made of the same checks."""
    (one, _), (other, params) = OTHERS[which]
    wanted = {"to": "2026-11-17", **params} if "from" in params else (params or ASKED[other])
    apart = week_before(evening())  # the same evening on a hub of its own, where the other is asked by itself
    by_itself = apart.c.get(other, params=wanted, headers=apart.manager()).json()
    hub = Held(monkeypatch)
    hub.ask("one", one)
    assert hub.replaying.wait(WAIT)
    hub.ask("other", other, **wanted)
    assert hub.looked(4)
    got = hub.done()
    assert got["other"] == by_itself and got["one"] != got["other"]


def _one_more_check(hub: Held) -> None:
    hub.h.table("late", at(20, 30), table="9")
    hub.h.ring("late", "L1", BEER, at(20, 31))


def _the_aim_set(hub: Held) -> None:
    assert hub.h.c.put("/settings/food_cost", json={"aim_percent": 28}, headers=hub.auth).status_code == 200


def _the_menu_saved(hub: Held) -> None:
    menu = hub.h.c.app.state.menu  # type: ignore[attr-defined]
    menu.save(copy.deepcopy(menu.defs), actor="test")


@pytest.mark.parametrize(
    ("path", "change"),
    [
        ("/reports/dishes", _one_more_check),
        ("/reports/dishes", _the_aim_set),
        ("/reports/dishes", _the_menu_saved),
        ("/reports/dishes/weeks", _the_aim_set),
    ],
)
def test_a_change_made_while_it_is_worked_out_is_in_the_answer_of_whoever_asks_after_it(
    monkeypatch: pytest.MonkeyPatch, path: str, change: Callable[[Held], None]
):
    hub = Held(monkeypatch)
    reckoned: list[int] = []
    for reckons in ("dishes_report", "food_cost_weeks"):
        plain = getattr(sales_module, reckons)

        def counted(*args: Any, plain: Callable[..., Any] = plain, **kwargs: Any) -> Any:
            reckoned.append(1)
            return plain(*args, **kwargs)

        monkeypatch.setattr(sales_module, reckons, counted)
    hub.ask("first", path)
    assert hub.replaying.wait(WAIT)
    change(hub)
    looks = hub.looks
    hub.ask("later", path)
    assert hub.looked(looks + 2)
    got = hub.done()
    assert len(reckoned) == 2, "the later one is not handed the answer from before the change"
    if change is _one_more_check:
        assert got["later"]["span"]["count"] == got["first"]["span"]["count"] + 1
    if change is _the_aim_set:
        assert got["first"] != got["later"]
        said = got["later"] if path == "/reports/dishes" else got["later"]["weeks"][0]
        assert said["aim_percent"] == 28 and "aim_percent" not in str(got["first"])
