"""What changed in the mirror of the old POS's file (pos.oldpos.watch): the cable's end is fed frames as the
relay sends them, and the watch is asked what is new."""

from __future__ import annotations

import json
import os
import struct
from pathlib import Path

from pos.oldpos.cable import HELLO, ORDER, Cable, digest_of, frame
from pos.oldpos.watch import KEPT, LIVE_SECONDS, MENU, Watch, day_of, main, words

from .test_reader import dish, menu_dat, record

DAY = b"042326"
OLD_MENU = menu_dat(("C13", "BASIL CHICKEN"), ("~11", "NO MSG"))


class Ends:
    """The cable's end and the watch on one directory, and a clock for both. The bridge ran the day before,
    so the day's file is a new day to it and not a beginning, unless `ran_before` is False."""

    def __init__(self, directory: Path, *, menu: bool = True, ran_before: bool = True) -> None:
        self.directory = directory
        self.at = 1000.0
        self.seq = 0
        directory.mkdir(parents=True, exist_ok=True)
        if menu:
            (directory / MENU).write_bytes(OLD_MENU)
        if ran_before:
            (directory / KEPT).write_text(json.dumps({"file": "042226", "most": 40}))
        self.cable = Cable(directory, now=lambda: self.at)
        self.watch = Watch(directory, now=lambda: self.at)

    def hello(self, records: int, name: bytes = DAY, *, settled: bool = False) -> None:
        """The relay's hello. `settled`: it says the hub holds every order, and which (as the hub does hold)."""
        self.seq += 1
        self.at += 2
        held = (len(self.cable.held), digest_of(self.cable.held)) if settled else (0, 0)
        self.cable.feed(frame(HELLO, self.seq, 0, name + struct.pack("<HBHHBHH", records, settled, *held, 2, 0, 0)))

    def again(self) -> None:
        """The API started again: a new watch on what the old one kept."""
        self.watch = Watch(self.directory, now=lambda: self.at)

    def order(self, number: int, *dishes: bytes, whole: bytes | None = None) -> None:
        self.seq += 1
        self.at += 2
        raw = whole if whole is not None else record(number, 8, list(dishes), table="K3")
        self.cable.feed(frame(ORDER, self.seq, number, raw[: 512 + 36 * max(1, len(dishes))]))

    def numbers(self) -> list[str]:
        look = self.watch.look()
        for order in look.orders:
            self.watch.taken(order.number)
        return [order.number for order in look.orders]


def test_a_file_is_named_by_its_day():
    assert day_of("042326") == "2026-04-23"
    assert day_of("133126") is None
    assert day_of("status") is None


def test_only_what_is_new_or_changed_is_given(tmp_path: Path):
    ends = Ends(tmp_path)
    assert ends.watch.look().day is None  # nothing heard yet
    ends.hello(3)
    ends.order(1, dish("C13", 1995))
    ends.order(2, dish("C13", 1995, qty=2))
    look = ends.watch.look()
    assert (look.day, [order.number for order in look.orders]) == ("2026-04-23", ["1", "2"])
    assert ends.watch.look().orders == look.orders  # not taken: given again
    for order in look.orders:
        ends.watch.taken(order.number)
    assert ends.numbers() == []
    ends.order(2, dish("C13", 1995, qty=2), dish("C13", 1995, mods=("~11",)))
    assert ends.numbers() == ["2"]
    assert ends.watch.status()["taken"] == 3


def test_a_new_order_is_seen_before_the_hello_that_counts_it(tmp_path: Path):
    ends = Ends(tmp_path)
    ends.hello(2)
    ends.order(1, dish("C13", 1995))
    assert ends.numbers() == ["1"]
    ends.order(2, dish("C13", 1995))  # the relay's next hello, with 3 records, is still to come
    assert ends.numbers() == ["2"]


def test_a_record_caught_half_written_waits(tmp_path: Path):
    ends = Ends(tmp_path)
    ends.hello(2)
    torn = record(1, 8, [dish("C13", 1995)], table="K3", subtotal=5)
    ends.order(1, dish("C13", 1995), whole=torn)
    look = ends.watch.look()
    assert (look.orders, look.waiting) == ((), (1,))
    ends.order(1, dish("C13", 1995))
    assert ends.numbers() == ["1"]
    assert ends.watch.status()["waiting"] == []


def test_what_lies_past_the_files_end_is_not_read(tmp_path: Path):
    ends = Ends(tmp_path)
    ends.hello(4, name=b"042226")
    ends.order(3, dish("C13", 1995))
    ends.hello(2)  # a new day's file, shorter than the mirror an earlier day left under... its own name
    ends.order(1, dish("C13", 1995))
    assert ends.numbers() == ["1"]


def test_nothing_is_taken_without_the_old_menu(tmp_path: Path):
    ends = Ends(tmp_path, menu=False)
    ends.hello(2)
    ends.order(1, dish("C13", 1995))
    assert ends.numbers() == []
    assert ends.watch.status()["problem"] == "no_menu"
    (tmp_path / MENU).write_bytes(OLD_MENU)
    assert ends.numbers() == ["1"]
    assert ends.watch.status()["problem"] is None


def test_a_day_that_got_shorter_is_stopped_and_stays_stopped(tmp_path: Path):
    ends = Ends(tmp_path)
    ends.hello(4)
    for number in (1, 2, 3):
        ends.order(number, dish("C13", 1995))
    assert ends.numbers() == ["1", "2", "3"]
    ends.hello(0)  # the relay lost sight of the file for a moment: nothing is concluded
    assert ends.numbers() == []
    assert ends.watch.status()["problem"] is None
    ends.hello(3)  # renumbered on the old POS: order 3 is now order 2
    ends.order(2, dish("C13", 1995, qty=3))
    assert ends.numbers() == []
    assert ends.watch.status()["problem"] == "shorter"
    again = Watch(tmp_path, now=lambda: ends.at)  # the hub started again
    assert again.look().orders == ()
    assert again.status()["problem"] == "shorter"
    os.remove(tmp_path / "042326.stopped")  # somebody looked, and says go on
    assert [order.number for order in again.look().orders] == ["1", "2"]
    assert Watch(tmp_path, now=lambda: ends.at).look().day == "2026-04-23"  # and it holds through a restart
    assert not (tmp_path / "042326.stopped").exists()


def test_a_shorter_file_shows_after_a_restart_too(tmp_path: Path):
    ends = Ends(tmp_path)
    ends.hello(4)
    ends.order(3, dish("C13", 1995))
    assert ends.numbers() == ["3"]
    ends.hello(3)
    again = Watch(tmp_path, now=lambda: ends.at)
    assert again.look().orders == ()
    assert again.status()["problem"] == "shorter"


def test_a_silent_relay_shows(tmp_path: Path):
    ends = Ends(tmp_path)
    ends.hello(2)
    ends.watch.look()
    assert ends.watch.status()["relay_silent"] is False
    ends.at += 120
    assert ends.watch.status()["relay_silent"] is True


def test_how_the_bridge_stands_in_words(tmp_path: Path):
    said, well = words(tmp_path, 1000.0)
    assert not well and "Nothing has come down the cable" in said[0]
    ends = Ends(tmp_path)
    ends.hello(4)
    ends.order(1, dish("C13", 1995))
    said, well = words(tmp_path, ends.at + 3)
    assert well, said
    assert "heard 3 s ago" in said[0] and "042326 (2026-04-23): 3 orders" in said[1]
    said, well = words(tmp_path, ends.at + 600)
    assert not well and "SILENT: last heard 10 min ago" in said[0]
    (tmp_path / MENU).unlink()
    said, well = words(tmp_path, ends.at + 3)
    assert not well and any("MENU.DAT is NOT here" in line for line in said)


def test_a_stopped_day_is_said_and_taken_up_when_somebody_says_so(tmp_path: Path, capsys):
    ends = Ends(tmp_path)
    ends.hello(4)
    ends.order(3, dish("C13", 1995))
    assert ends.numbers() == ["3"]
    ends.hello(3)
    ends.order(2, dish("C13", 1995))
    assert ends.numbers() == []
    said, well = words(tmp_path, ends.at)
    assert not well and any(line.startswith("STOPPED") for line in said)
    assert main([str(tmp_path), "--resume"]) == 0
    assert "1 stopped day(s) taken up again" in capsys.readouterr().out
    assert ends.numbers() == ["2"]


# --- a bridge that begins in the middle of a day ---------------------------------------------------------------


def quiet_and_loud(ends: Ends) -> tuple[list[str], list[str]]:
    """One look, all of it taken: the numbers that go on without a ticket, and those that print."""
    look = ends.watch.look()
    for order in look.orders:
        ends.watch.taken(order.number)
    numbers = [order.number for order in look.orders]
    return [n for n in numbers if n in look.quiet], [n for n in numbers if n not in look.quiet]


def test_a_bridge_that_begins_waits_for_the_whole_day_and_takes_it_quietly(tmp_path: Path):
    ends = Ends(tmp_path, ran_before=False)
    ends.hello(4)
    ends.order(1, dish("C13", 1995))
    ends.order(2, dish("C13", 1995))
    assert ends.watch.look().orders == ()  # the relay has not sent it all: nothing is taken yet
    assert ends.watch.status()["beginning"] is True
    ends.order(3, dish("C13", 1995))
    assert ends.watch.look().orders == ()  # all is here, and the relay has not said so
    ends.hello(4, settled=True)
    assert quiet_and_loud(ends) == (["1", "2", "3"], [])
    assert (ends.watch.status()["beginning"], ends.watch.status()["began_with"]) == (False, 3)
    ends.order(4, dish("C13", 1995))  # rung after the bridge began
    ends.order(2, dish("C13", 1995), dish("C13", 1995, mods=("~11",)))  # and a dish added to one from before
    assert quiet_and_loud(ends) == ([], ["2", "4"])
    lines, well = words(tmp_path, ends.at)
    assert well and any("began on this day with 3 orders already rung" in line for line in lines)


def test_a_beginning_goes_by_no_status_that_an_earlier_run_left(tmp_path: Path):
    ends = Ends(tmp_path, ran_before=False)
    ends.hello(2)
    ends.order(1, dish("C13", 1995))
    ends.hello(2, settled=True)
    ends.at += LIVE_SECONDS + 60  # the cable's end has been off since: what it said is old
    assert ends.watch.look().orders == () and ends.watch.status()["beginning"] is True
    lines, _ = words(tmp_path, ends.at)
    assert any("The bridge is beginning" in line for line in lines)
    ends.hello(2, settled=True)
    assert quiet_and_loud(ends) == (["1"], [])


def test_an_order_is_quiet_once_also_when_the_api_starts_again_in_between(tmp_path: Path):
    ends = Ends(tmp_path, ran_before=False)
    ends.hello(3)
    ends.order(1, dish("C13", 1995))
    ends.order(2, dish("C13", 1995))
    ends.hello(3, settled=True)
    look = ends.watch.look()
    assert look.quiet == {"1", "2"}
    ends.watch.taken("1")  # and the API stops before the second is stored
    ends.again()
    assert quiet_and_loud(ends) == (["2"], ["1"])  # 1 is read again (and changes nothing on the POS): 2 is still quiet
    ends.order(2, dish("C13", 1995, qty=2))
    ends.again()
    assert quiet_and_loud(ends)[1] == ["1", "2"]


def test_a_new_day_on_a_bridge_that_runs_is_no_beginning(tmp_path: Path):
    ends = Ends(tmp_path)  # it ran yesterday
    ends.hello(3)
    ends.order(1, dish("C13", 1995))
    ends.order(2, dish("C13", 1995))
    assert quiet_and_loud(ends) == ([], ["1", "2"])  # rung before the hub looked, and the kitchen has not had them


def test_a_bridge_that_was_switched_off_begins_anew(tmp_path: Path, capsys):
    ends = Ends(tmp_path)
    ends.hello(2)
    ends.order(1, dish("C13", 1995))
    assert quiet_and_loud(ends) == ([], ["1"])
    assert main([str(tmp_path), "--forget"]) == 0  # hubctl oldpos off
    assert not (tmp_path / KEPT).exists() and not (tmp_path / "status.json").exists()
    ends = Ends(tmp_path, ran_before=False)  # hubctl oldpos on, hours later: the mirror is as it was left
    assert ends.watch.look().orders == ()
    ends.hello(3)
    assert ends.watch.look().orders == ()  # the mirror holds order 1 as it was; the relay has not sent it again
    ends.order(1, dish("C13", 1995), dish("C13", 1995))
    ends.order(2, dish("C13", 1995))
    ends.hello(3, settled=True)
    assert quiet_and_loud(ends) == (["1", "2"], [])


def test_an_order_rung_between_the_relays_word_and_the_look_is_not_one_of_the_quiet_ones(tmp_path: Path):
    ends = Ends(tmp_path, ran_before=False)
    ends.hello(2)
    ends.order(1, dish("C13", 1995))
    ends.hello(2, settled=True)  # the two ends agree: the file is 2 records long, and all of it is here
    ends.order(2, dish("C13", 1995))  # rung now, before the hub has looked
    assert quiet_and_loud(ends) == (["1"], ["2"])
