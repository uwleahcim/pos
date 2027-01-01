"""The machine a hub runs on keeps the restaurant's time (docs/hub-operations.md, "The clock"). Ubuntu Server is
installed on UTC, and until December 2026 nothing changed that: 4:30, when a hub may restart for a security update,
was half past eleven in the evening in the restaurant, the night's backup was made at twenty to eleven, and every
time hubctl said was five hours off."""

from __future__ import annotations

import pytest

from .test_bootstrap import a_machine
from .test_update import an_update_waits, at

ASKED = "timedatectl show --property=Timezone --value"


def on(hub, zone: str) -> None:
    hub.rule("timedatectl", has=["show"], out=f"{zone}\n")


def put_on(hub) -> list[str]:
    return [line.removeprefix("timedatectl set-timezone ") for line in hub.asked("timedatectl") if line != ASKED]


@pytest.mark.parametrize("utc", ["Etc/UTC", "UTC"])
def test_a_machine_that_was_left_on_utc_is_put_on_the_restaurants_time(hub, utc):
    on(hub, utc)
    done = hub.hubctl("watch", "time")
    assert done.returncode == 0, done.stderr
    assert put_on(hub) == ["America/New_York"]
    assert "was on UTC" in done.stdout and "America/New_York" in done.stdout


def test_the_time_is_the_one_the_hubs_file_names(hub):
    on(hub, "Etc/UTC")
    hub.env_file.write_text("POS_NODE=hub1\nPOS_TIMEZONE=America/Chicago\n")
    assert "America/Chicago" in hub.hubctl("watch", "time").stdout
    assert put_on(hub) == ["America/Chicago"]


@pytest.mark.parametrize(
    ("machine", "restaurant"),
    [("America/New_York", ""), ("America/Los_Angeles", ""), ("Etc/UTC", "Etc/UTC"), ("UTC", "Etc/UTC"), ("", "")],
)
def test_a_machine_that_is_on_any_other_time_was_put_there_by_somebody_and_stays(hub, machine, restaurant):
    on(hub, machine)
    hub.env_file.write_text(f"POS_NODE=hub1\nPOS_TIMEZONE={restaurant}\n")
    done = hub.hubctl("watch", "time")
    assert (done.returncode, done.stdout, done.stderr) == (0, "", "")
    assert put_on(hub) == []


def test_the_newest_backup_is_still_the_newest(hub):
    """A backup is named by the clock, and the newest is found by its name: with the names of the time on UTC, one
    made in the first five hours after the change would have stood behind one that is older."""
    on(hub, "Etc/UTC")
    for name in (
        "pos-20260703-034512.sql.gz",  # in summer it is four hours
        "pos-20261227-034201.sql.gz",
        "pos-20261227-174500.sql.gz",
        "pos-20261227-174500_2.sql.gz",
    ):
        hub.a_backup(name, text=name)
    (hub.backups / "tried").write_text("20261227-034240 pos-20261227-034201.sql.gz ok\n")
    (hub.backups / "from-the-old-hub.sql.gz").write_bytes(b"x")
    assert hub.hubctl("watch", "time").returncode == 0
    assert [file.name for file in hub.backup_files()] == [
        "from-the-old-hub.sql.gz",
        "pos-20260702-234512.sql.gz",
        "pos-20261226-224201.sql.gz",
        "pos-20261227-124500.sql.gz",
        "pos-20261227-124500_2.sql.gz",
        "tried",
    ]
    assert (hub.backups / "tried").read_text() == "20261227-034240 pos-20261226-224201.sql.gz ok\n"


def test_a_backup_that_somebody_named_keeps_its_name(hub):
    on(hub, "Etc/UTC")
    hub.a_backup("pos-2026-12-24.sql.gz")
    done = hub.hubctl("watch", "time")
    assert (done.returncode, done.stderr) == (0, "")
    assert [file.name for file in hub.backup_files()] == ["pos-2026-12-24.sql.gz"]


def test_two_backups_are_never_one(hub):
    """In the hour that comes twice in November two of them would get one name: the second keeps its own."""
    on(hub, "Etc/UTC")
    hub.a_backup("pos-20261101-053000.sql.gz")
    hub.a_backup("pos-20261101-063000.sql.gz")
    assert hub.hubctl("watch", "time").returncode == 0
    assert [file.name for file in hub.backup_files()] == ["pos-20261101-013000.sql.gz", "pos-20261101-063000.sql.gz"]


def test_a_machine_that_does_not_know_the_time_is_said_and_nothing_is_renamed(hub):
    on(hub, "Etc/UTC")
    hub.rule("timedatectl", has=["set-timezone"], err="Failed to set time zone: Invalid time zone\n", code=1)
    hub.a_backup("pos-20261227-034201.sql.gz")
    done = hub.hubctl("watch", "time")
    assert done.returncode != 0
    assert "sudo timedatectl set-timezone America/New_York" in done.stderr
    assert [file.name for file in hub.backup_files()] == ["pos-20261227-034201.sql.gz"]


def test_a_machine_without_the_program_is_left_as_it_is(hub):
    hub.rule("timedatectl", code=127)
    done = hub.hubctl("watch", "time")
    assert (done.returncode, done.stdout, done.stderr) == (0, "", "")


# --- when it is done --------------------------------------------------------------------------------------------------


def test_an_update_puts_a_hub_in_use_right_once_the_new_version_is_up(hub):
    an_update_waits(hub)
    on(hub, "Etc/UTC")
    done = hub.hubctl("update")
    assert done.returncode == 0, done.stderr
    order = hub.asked()
    assert at(order, "curl", "127.0.0.1:8000/health") < at(order, "timedatectl", "set-timezone America/New_York")
    assert "keeps the restaurant's time" in done.stdout and "Updated (" in done.stdout


def test_an_update_goes_on_when_that_cannot_be_done(hub):
    an_update_waits(hub)
    on(hub, "Etc/UTC")
    hub.rule("timedatectl", has=["set-timezone"], code=1)
    done = hub.hubctl("update")
    assert done.returncode == 0 and "Updated (" in done.stdout


def test_an_update_that_does_not_come_up_changes_no_time(hub):
    an_update_waits(hub)
    on(hub, "Etc/UTC")
    hub.rule("curl", like=r"127\.0\.0\.1:8000/health", code=7)
    assert hub.hubctl("update", POS_HEALTH_WAIT="1").returncode != 0
    assert put_on(hub) == []


@pytest.mark.parametrize("new", [True, False])
def test_the_script_that_sets_a_hub_up_does_it_too(hub, new):
    a_machine(hub, new=new)
    on(hub, "Etc/UTC")
    done = hub.run("bootstrap.sh", "--name", "pos-hub1", "--lan", "10.27.1.0/24")
    assert done.returncode == 0, done.stderr
    assert put_on(hub) == ["America/New_York"]
    order = hub.asked()
    # (before the night's backup is given its hour, and before anything is named by the clock)
    assert at(order, "timedatectl", "set-timezone") < at(order, "docker build")


def test_the_status_says_what_time_the_machine_has(hub):
    hub.rule("date", like=r"^\+%H:%M %Z$", out="12:50 EST\n")
    assert "time: 12:50 EST; " in hub.hubctl("status").stdout
