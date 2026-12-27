"""Audit of 2026-11-29, 4.3: the time clock under a second hand, on the nights the clocks change, and with a
shift the hub closed that a manager put back on the clock.

Hours are never rewritten in silence (pos/timeclock.py). They were, when two hands changed one shift in the
same moment: each read it, each wrote the whole of it back, and the later one undid the earlier, whose line
stayed in the log all the same."""

from __future__ import annotations

import os
import threading
from datetime import datetime

import pytest

from pos import localtime
from pos.timeclock import ClockStore, Entry, Refused, Shift, Stale, TimeClock, night_cutoff_ms

from .test_timeclock import HOUR, MINUTE, Wall, at

DSN = os.environ.get("POS_TEST_DATABASE_URL")


def local(month: int, day: int, hour: int, minute: int = 0, *, fold: int = 0) -> int:
    """A time on the restaurant's own clock in 2026. `fold=1` is the second time the clock shows it, in the
    hour that comes twice when the clocks go back."""
    return int(datetime(2026, month, day, hour, minute, tzinfo=localtime.zone(), fold=fold).timestamp() * 1000)


# --- a shift the hub closed, put back on the clock ----------------------------------------------------------------


def test_a_shift_the_hub_closed_and_a_manager_put_back_on_the_clock_is_closed_again_when_nobody_ends_it():
    """The line the hub writes when it closes a shift was named after the shift alone: the second time, the
    log had that line already, nothing was written, and the shift ran on for ever."""
    wall = Wall(at(18, day=16))
    clock = TimeClock(now_ms=wall)
    shift_id = clock.punch("s1", "Amy", "server", "in")["shift"]["shift_id"]
    wall.now = at(9, day=17)
    (closed,) = clock.sweep()
    assert (closed.out_ms, closed.closed_by) == (at(4, day=17), "system")
    # the manager: she is here today and the hub's shift has the wrong day on it
    again = clock.edit(shift_id, in_ms=at(8, 30, day=17), reason="Clocked in on the wrong day", by_id="s3", by="Mike")
    assert again.open
    wall.now = at(9, day=18)  # and she went home without a word, once more
    (closed,) = clock.sweep()
    assert (closed.out_ms, closed.closed_by) == (at(4, day=18), "system")
    assert clock.on_now() == [] and clock.sweep() == []
    assert [e.action for e in clock.store.log({shift_id})] == ["in", "auto_out", "edit", "auto_out"]


# --- the nights the clocks change ---------------------------------------------------------------------------------


def test_on_the_night_the_clocks_go_back_an_early_start_is_told_by_the_hours_that_really_pass():
    """1 November 2026: two o'clock becomes one o'clock again. From half past one (the first time) to four
    is three and a half hours of work, not two and a half: that is the night's last shift, not the next
    day's first, and it is closed at four this morning."""
    assert night_cutoff_ms(local(11, 1, 1, 30)) == local(11, 1, 4)
    assert night_cutoff_ms(local(11, 1, 0, 30)) == local(11, 1, 4)
    # half past one the second time is two and a half hours before four: tomorrow's start
    assert night_cutoff_ms(local(11, 1, 1, 30, fold=1)) == local(11, 2, 4)
    assert local(11, 1, 4) - local(11, 1, 1, 30) == 3 * HOUR + 30 * MINUTE


def test_on_the_night_the_clocks_go_forward_too():
    """8 March 2026: two o'clock becomes three. From a quarter to one to four is two hours and a quarter."""
    assert local(3, 8, 4) - local(3, 8, 0, 45) == 2 * HOUR + 15 * MINUTE
    assert night_cutoff_ms(local(3, 8, 0, 45)) == local(3, 9, 4)
    assert night_cutoff_ms(local(3, 7, 23, 59)) == local(3, 8, 4)  # three hours and a minute


def test_an_ordinary_night_is_as_it_was():
    assert night_cutoff_ms(at(0, 59, day=17)) == at(4, day=17)
    assert night_cutoff_ms(at(1, 0, day=17)) == at(4, day=17)  # three hours to the minute
    assert night_cutoff_ms(at(1, 1, day=17)) == at(4, day=18)


# --- two hands on one shift ---------------------------------------------------------------------------------------


class Meanwhile(ClockStore):
    """A store where something else happens between a hand's reading and its writing: `then` runs once,
    just before the next write."""

    def __init__(self) -> None:
        super().__init__()
        self.then = None

    def write(self, shift: Shift, entry: Entry, **how) -> bool:
        then, self.then = self.then, None
        if then is not None:
            then()
        return super().write(shift, entry, **how)


def amy_on_the_clock() -> tuple[TimeClock, Meanwhile, Wall, str]:
    store, wall = Meanwhile(), Wall(at(16))
    clock = TimeClock(store, now_ms=wall)
    shift_id = clock.punch("s1", "Amy", "server", "in")["shift"]["shift_id"]
    wall.now = at(22)
    return clock, store, wall, shift_id


def test_a_correction_made_over_a_shift_that_changed_meanwhile_is_refused_and_undoes_nothing():
    clock, store, wall, shift_id = amy_on_the_clock()
    store.then = lambda: clock.punch("s1", "Amy", "server", "out")  # she clocks out as the manager saves
    with pytest.raises(Refused) as err:
        clock.edit(shift_id, in_ms=at(15, 30), reason="Set up early", by_id="s3", by="Mike")
    assert err.value.code == "changed"
    kept = store.shift(shift_id)
    assert (kept.in_ms, kept.out_ms, kept.closed_by, kept.edited) == (at(16), at(22), "self", False)
    assert [e.action for e in store.log({shift_id})] == ["in", "out"]
    # the manager looks again, and corrects what is there now
    fixed = clock.edit(shift_id, in_ms=at(15, 30), out_ms=at(22), reason="Set up early", by_id="s3", by="Mike")
    assert (fixed.in_ms, fixed.out_ms) == (at(15, 30), at(22))


def test_a_punch_made_over_a_shift_that_changed_meanwhile_is_made_on_the_shift_as_it_is_now():
    clock, store, wall, shift_id = amy_on_the_clock()
    store.then = lambda: clock.edit(shift_id, in_ms=at(15, 30), reason="Set up early", by_id="s3", by="Mike")
    told = clock.punch("s1", "Amy", "server", "out")
    assert told["state"] == "out"
    kept = store.shift(shift_id)
    assert (kept.in_ms, kept.out_ms, kept.edited) == (at(15, 30), at(22), True)  # the correction and the punch
    assert [e.action for e in store.log({shift_id})] == ["in", "edit", "out"]


def test_a_shift_taken_off_over_one_that_changed_meanwhile_is_refused():
    clock, store, wall, shift_id = amy_on_the_clock()
    store.then = lambda: clock.punch("s1", "Amy", "server", "break_start")
    with pytest.raises(Refused) as err:
        clock.remove(shift_id, reason="Punched by mistake", by_id="s3", by="Mike")
    assert err.value.code == "changed"
    kept = store.shift(shift_id)
    assert not kept.removed and kept.on_break


def test_the_hub_does_not_close_a_shift_over_a_correction_made_at_that_moment():
    store, wall = Meanwhile(), Wall(at(16))
    clock = TimeClock(store, now_ms=wall)
    shift_id = clock.punch("s1", "Amy", "server", "in")["shift"]["shift_id"]
    wall.now = at(9, day=17)
    # a manager's correction lands between the hub's reading of the open shifts and its writing
    opened = store.open_shifts()
    clock.edit(shift_id, in_ms=at(16), out_ms=at(23), reason="Left at eleven", by_id="s3", by="Mike")
    store.open_shifts = lambda: opened  # type: ignore[method-assign]
    assert clock.sweep() == []
    kept = store.shift(shift_id)
    assert (kept.out_ms, kept.closed_by) == (at(23), "manager")
    assert [e.action for e in store.log({shift_id})] == ["in", "auto_out", "edit"]


def test_a_store_writes_nothing_over_a_shift_that_is_not_as_it_was_read():
    store = ClockStore()
    was = Shift("sh1", "s1", "Amy", "server", at(16))
    assert store.write(was, Entry("e1", "sh1", "s1", "in", at(16)), was=None)
    out = Shift("sh1", "s1", "Amy", "server", at(16), at(22), (), "self")
    assert store.write(out, Entry("e2", "sh1", "s1", "out", at(22)), was=was)
    with pytest.raises(Stale):  # read before the clock-out, written after it
        store.write(Shift("sh1", "s1", "Amy", "server", at(15)), Entry("e3", "sh1", "s1", "edit", at(22)), was=was)
    with pytest.raises(Stale):  # a shift that was to be new, and is there
        store.write(was, Entry("e4", "sh1", "s1", "in", at(16)), was=None)
    assert store.shift("sh1") == out and [e.entry_id for e in store.log({"sh1"})] == ["e1", "e2"]
    assert store.write(out, Entry("e2", "sh1", "s1", "out", at(22)), was=was) is False  # the same punch sent twice


# --- one punch, sent twice in the same moment ---------------------------------------------------------------------


class TappedAgain(ClockStore):
    """A store where the other copy of a punch lands just after a look for it: `then` runs once, when the
    next look for a punch in the log has been answered."""

    def __init__(self) -> None:
        super().__init__()
        self.then = None

    def entry(self, entry_id: str) -> Entry | None:
        found = super().entry(entry_id)
        then, self.then = self.then, None
        if then is not None:
            then()
        return found


STANDS = {"in": "in", "break_start": "break", "break_end": "in", "out": "out"}
BEFORE = {"in": [], "break_start": ["in"], "break_end": ["in", "break_start"], "out": ["in"]}


@pytest.mark.parametrize("action", ["in", "break_start", "break_end", "out"])
def test_a_punch_sent_twice_in_the_same_moment_is_answered_as_done_both_times(action):
    """The hub was slow to answer and the person tapped again: two copies of one punch, by its id. One
    looked for the punch in the log and found none; by the time it looked at where the person stood, the
    other had written. It was told "already on the clock" (or not on it, on a break already, on none) for
    a punch that had just been done (the shift test of 2026-12-25: 21 of 320 copies)."""
    store, wall = TappedAgain(), Wall(at(16))
    clock = TimeClock(store, now_ms=wall)
    for earlier in BEFORE[action]:
        clock.punch("s1", "Amy", "server", earlier)
    wall.now = at(17)
    store.then = lambda: clock.punch("s1", "Amy", "server", action, device="t1", punch_id="p-1")
    told = clock.punch("s1", "Amy", "server", action, device="t2", punch_id="p-1")  # tapped again
    assert (told["punched"], told["state"]) == (action, STANDS[action])
    (shift,) = store.began(0, at(23))
    made = [e for e in store.log({shift.shift_id}) if e.action == action]
    assert [(e.entry_id, e.device) for e in made] == [("p-1", "t1")]  # and it counts once
    assert told["shift"]["shift_id"] == shift.shift_id


def test_a_punch_that_does_not_fit_where_the_person_stands_is_still_refused():
    store, wall = TappedAgain(), Wall(at(16))
    clock = TimeClock(store, now_ms=wall)
    clock.punch("s1", "Amy", "server", "in", punch_id="p-1")
    # another punch, on another screen, lands as this one is made: it is not this punch, and this one does not fit
    store.then = lambda: clock.punch("s1", "Amy", "server", "out", punch_id="p-2")
    with pytest.raises(Refused) as err:
        clock.punch("s1", "Amy", "server", "break_start", punch_id="p-3")
    assert err.value.code == "not_in"
    with pytest.raises(Refused) as err:
        clock.punch("s2", "Ben", "bartender", "out", punch_id="p-1")  # a punch id that is somebody else's
    assert err.value.code == "bad_punch"


# --- the same in PostgreSQL ---------------------------------------------------------------------------------------


@pytest.fixture
def pg():
    import psycopg

    from pos.timeclock import PgClockStore

    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS clock_shift, schema_migrations")
        conn.execute("DROP TABLE IF EXISTS clock_log, schema_migrations")
    store = PgClockStore(DSN)
    try:
        yield store
    finally:
        store.close()


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_on_postgresql_nothing_is_written_over_a_shift_that_is_not_as_it_was_read(pg):
    was = Shift("sh1", "s1", "Amy", "server", at(16))
    assert pg.write(was, Entry("e1", "sh1", "s1", "in", at(16)), was=None)
    out = Shift("sh1", "s1", "Amy", "server", at(16), at(22), (), "self")
    assert pg.write(out, Entry("e2", "sh1", "s1", "out", at(22)), was=was)
    with pytest.raises(Stale):
        pg.write(Shift("sh1", "s1", "Amy", "server", at(15)), Entry("e3", "sh1", "s1", "edit", at(22)), was=was)
    with pytest.raises(Stale):
        pg.write(was, Entry("e4", "sh1", "s1", "in", at(16)), was=None)
    assert pg.shift("sh1") == out
    assert [e.entry_id for e in pg.log({"sh1"})] == ["e1", "e2"]  # the refused ones left no line either
    assert pg.write(out, Entry("e2", "sh1", "s1", "out", at(22)), was=was) is False


def two_at_once(store: ClockStore, n: int) -> list[str]:
    """Two hands that each read shift `n` open and write their clock-out at the same moment (`a` at nine,
    `b` at ten): who was written, and `stale` for the one that was told the shift had changed."""
    shift_id, staff_id = f"sh{n}", f"s{n}"
    was = Shift(shift_id, staff_id, "Amy", "server", at(16))
    store.write(was, Entry(f"in{n}", shift_id, staff_id, "in", at(16)), was=None)
    together = threading.Barrier(2)
    outcomes: list[str] = []

    def hand(which: str) -> None:
        out = at(21 if which == "a" else 22)
        after = Shift(shift_id, staff_id, "Amy", "server", at(16), out, (), "self")
        together.wait(10)
        try:
            store.write(after, Entry(f"{which}{n}", shift_id, staff_id, "out", out), was=was)
            outcomes.append(which)
        except Stale:
            outcomes.append("stale")

    hands = [threading.Thread(target=hand, args=(which,)) for which in ("a", "b")]
    for thread in hands:
        thread.start()
    for thread in hands:
        thread.join(30)
    return outcomes


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_on_postgresql_of_two_hands_writing_at_once_one_is_told_the_shift_changed(pg):
    """Each of them read the shift open; both write at the same moment, many times over: every time exactly
    one of them is written, and the shift and its log agree."""
    for n in range(40):
        outcomes = two_at_once(pg, n)
        assert len(outcomes) == 2 and outcomes.count("stale") == 1, outcomes
        winner = next(o for o in outcomes if o != "stale")
        assert pg.shift(f"sh{n}").out_ms == at(21 if winner == "a" else 22)
        assert [e.entry_id for e in pg.log({f"sh{n}"})] == [f"in{n}", f"{winner}{n}"]


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_on_postgresql_a_shift_put_back_on_the_clock_is_closed_again(pg):
    wall = Wall(at(18, day=16))
    clock = TimeClock(pg, now_ms=wall)
    shift_id = clock.punch("s1", "Amy", "server", "in")["shift"]["shift_id"]
    wall.now = at(9, day=17)
    assert len(clock.sweep()) == 1
    clock.edit(shift_id, in_ms=at(8, 30, day=17), reason="Clocked in on the wrong day", by_id="s3", by="Mike")
    wall.now = at(9, day=18)
    (closed,) = clock.sweep()
    assert (closed.out_ms, closed.closed_by) == (at(4, day=18), "system") and pg.open_shifts() == []
