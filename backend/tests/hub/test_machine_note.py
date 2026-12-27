"""What the watch writes down for the app (`/opt/pos/machine/state.json`): the disk, the backups, and when the
hub was started again (docs/hub-operations.md, "What a manager sees of it in the app").

The hub's program is held in: it sees neither the machine's disk nor its backups, and it cannot say that it was
down, because it was. The watch knows all of it, so it leaves a note where the hub can read it, each minute."""

from __future__ import annotations

import json
import os
import time
from typing import Any

import pytest

from .rig import Hub, mode
from .test_watch import CANNOT, MUTE, health, looks, stands

ROOM = "Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/sda1 100 {0} 9 {0}% /\n"


@pytest.fixture(autouse=True)
def a_hub_that_is_well(hub: Hub) -> None:
    hub.a_backup("pos-20261224-034100.sql.gz", days_old=0.25)
    hub.rule("df", out=ROOM.format(34))


def note(hub: Hub) -> dict[str, Any]:
    return json.loads((hub.home / "machine" / "state.json").read_text())


def started_at(hub: Hub, boot: str) -> None:
    """The machine as Linux names each start of it."""
    name = hub.root / "proc/sys/kernel/random/boot_id"
    name.parent.mkdir(parents=True, exist_ok=True)
    name.write_text(boot + "\n")


def seen_last(hub: Hub, minutes: int) -> None:
    """The note is that old: the last time the hub was seen to be well."""
    then = time.time() - minutes * 60
    os.utime(hub.home / "machine" / "state.json", (then, then))


def test_a_hub_that_is_well_says_so(hub):
    before = int(time.time())
    looks(hub, 1)
    said = note(hub)
    assert before <= said["at"] <= time.time() + 1
    assert said["disk"] == {"used": 34, "full": False}
    assert said["backup"]["nightly"] is True and said["backup"]["old"] is False
    assert abs(said["backup"]["at"] - (time.time() - 6 * 3600)) < 120
    assert said["backup"]["read_back"] is None  # none was tried out yet
    assert said["again"] == []
    # the hub's program is another user, and only reads it
    assert mode(hub.home / "machine" / "state.json") == "0o644"
    assert [f.name for f in (hub.home / "machine").iterdir()] == ["state.json"]  # nothing half written beside it


def test_what_is_wrong_is_in_it(hub):
    for backup in hub.backup_files():
        backup.unlink()
    hub.a_backup("pos-20261222-034100.sql.gz", days_old=50 / 24)
    (hub.backups / "tried").write_text("20261223-034500 pos-20261222-034100.sql.gz failed\n")
    hub.rule("df", out=ROOM.format(91))
    looks(hub, 1)
    said = note(hub)
    assert said["disk"] == {"used": 91, "full": True}
    assert said["backup"]["old"] is True and said["backup"]["read_back"] is False


def test_a_hub_with_no_backup_at_all(hub):
    for backup in hub.backup_files():
        backup.unlink()
    looks(hub, 1)
    assert note(hub)["backup"] == {"nightly": True, "at": None, "old": True, "read_back": None}


def test_a_hub_that_makes_none_by_itself_is_not_told_that_one_is_old(hub):
    for backup in hub.backup_files():
        backup.unlink()
    hub.rule("systemctl", has=["is-enabled"], code=1)
    looks(hub, 1)
    assert note(hub)["backup"] == {"nightly": False, "at": None, "old": False, "read_back": None}


def test_a_backup_that_was_read_back(hub):
    (hub.backups / "tried").write_text("20261224-034500 pos-20261224-034100.sql.gz ok\n")
    looks(hub, 1)
    assert note(hub)["backup"]["read_back"] is True


@pytest.mark.parametrize(
    ("answers", "status", "why"),
    [(MUTE, "exited", "stopped"), (MUTE, "running", "mute"), (CANNOT, "running", "trouble")],
)
def test_that_it_was_started_again_is_in_it_once_it_answers(hub, answers, status, why):
    looks(hub, 1)
    health(hub, answers)
    stands(hub, status)
    looks(hub, 4)
    health(hub, 0)
    looks(hub, 3)
    (once,) = note(hub)["again"]
    assert once["why"] == why and once["away"] == 4 and abs(once["at"] - time.time()) < 60


def test_a_start_that_takes_two_minutes_is_not(hub):
    looks(hub, 1)
    health(hub, MUTE)
    looks(hub, 2)
    health(hub, 0)
    looks(hub, 1)
    assert note(hub)["again"] == []


def test_the_newest_is_first_and_twenty_are_kept(hub):
    (hub.home / "watch.again").write_text("".join(f"{1766000000 + n} {n} stopped\n" for n in range(30)))
    looks(hub, 1)
    kept = note(hub)["again"]
    assert [once["away"] for once in kept] == list(range(29, 9, -1))


def test_a_machine_that_was_started_again_is_in_it(hub):
    """After a power cut everything comes up by itself, and nobody would know."""
    started_at(hub, "one")
    looks(hub, 2)
    assert note(hub)["again"] == []  # the first time it is seen is no start
    started_at(hub, "two")
    seen_last(hub, minutes=95)
    looks(hub, 2)
    (once,) = note(hub)["again"]
    assert once["why"] == "machine" and 94 <= once["away"] <= 96


def test_a_machine_whose_hub_takes_long_to_come_up_is_one_line_and_not_two(hub):
    started_at(hub, "one")
    looks(hub, 1)
    started_at(hub, "two")
    seen_last(hub, minutes=30)
    health(hub, MUTE)
    stands(hub, "exited")
    looks(hub, 4)
    health(hub, 0)
    looks(hub, 2)
    (once,) = note(hub)["again"]
    assert once["why"] == "machine" and 29 <= once["away"] <= 31


def test_turned_off_the_note_goes(hub):
    """It would stand there and say for ever how the disk was on that day."""
    hub.hubctl("watch", "on")
    started_at(hub, "one")
    looks(hub, 1)
    assert hub.hubctl("watch", "off").returncode == 0
    assert not (hub.home / "machine" / "state.json").exists()
    # and what the machine did meanwhile was not seen, so it is not said
    started_at(hub, "two")
    looks(hub, 1)
    assert note(hub)["again"] == []


def test_a_disk_with_no_room_for_the_note_does_not_stop_the_watch(hub):
    (hub.home / "machine").write_text("in the way")  # no folder can be made there, not by root either
    health(hub, MUTE)
    stands(hub, "exited")
    looks(hub, 3)
    health(hub, 0)
    looks(hub, 1)
    assert (hub.home / "machine").read_text() == "in the way"


def test_a_line_that_was_damaged_does_not_break_the_note(hub):
    (hub.home / "watch.again").write_text('1766000000 3 stopped\n"half\n1766000500 5 what"ever\n\n1766001000 7 mute\n')
    looks(hub, 1)
    assert [once["away"] for once in note(hub)["again"]] == [7, 3]
