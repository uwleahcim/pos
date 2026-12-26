"""`hubctl backup try`: a backup is put into a database of its own beside the hub's, read, and taken away again;
the night's backup does it once a week (docs/hub-operations.md, "Whether a backup can be put back")."""

from __future__ import annotations

import os
import time

import pytest

from .rig import Hub, mode

NAME = "pos-20261224-034100.sql.gz"


@pytest.fixture(autouse=True)
def a_hub_with_orders(hub: Hub) -> None:
    hub.rule("docker", has=["exec", "psql", "pos"], like="count.* FROM ops", out="51200\n")
    hub.rule("docker", has=["exec", "psql", "pos_try"], like="count.* FROM ops", out="51166\n")
    hub.rule("docker", has=["exec", "psql"], like="pg_database_size", out="400000\n")


def tried(hub: Hub) -> str:
    file = hub.backups / "tried"
    return file.read_text() if file.exists() else ""


def test_a_backup_is_loaded_read_and_taken_away_again(hub):
    hub.a_backup(NAME)
    hub.rule("docker", has=["psql", "-d", "pos_try", "--single-transaction"], stdin=True)
    done = hub.hubctl("backup", "try")
    assert done.returncode == 0, done.stderr
    assert f"{NAME} was put into a database of its own and read: 51166 steps of orders." in done.stdout
    asked = [line for line in hub.asked("docker") if "pos_try" in line]
    assert "DROP DATABASE IF EXISTS" in asked[0] and "CREATE DATABASE" in asked[1]
    assert "DROP DATABASE IF EXISTS" in asked[-1] and "WITH (FORCE)" in asked[-1]
    (load,) = hub.calls("docker", "--single-transaction")
    assert "CREATE TABLE ops" in load["stdin"]
    assert tried(hub).endswith(f" {NAME} ok\n") and mode(hub.backups / "tried") == "0o600"
    assert f"{NAME} was tried out on" in hub.hubctl("status").stdout
    assert "can be put back" in hub.hubctl("backup", "nightly", "status").stdout


def test_the_hubs_own_database_is_only_read(hub):
    hub.a_backup(NAME)
    hub.hubctl("backup", "try")
    for line in hub.asked("docker"):
        if "DROP" in line or "CREATE" in line or "--single-transaction" in line:
            assert "pos_try" in line, line


def test_a_backup_that_does_not_load_is_said_everywhere(hub):
    hub.a_backup(NAME)
    hub.rule("docker", has=["psql", "-d", "pos_try", "--single-transaction"], code=3)
    done = hub.hubctl("backup", "try")
    assert done.returncode == 1 and f"{NAME} did NOT load" in done.stderr
    assert "DROP DATABASE IF EXISTS" in [line for line in hub.asked("docker") if "pos_try" in line][-1]
    assert tried(hub).endswith(" failed\n")
    assert "could NOT be read back" in hub.hubctl("status").stdout
    hub.hubctl("watch", "run")
    assert "could not be read back" in (hub.home / "watch.log").read_text()


def test_a_backup_with_no_orders_of_a_hub_that_has_some_is_none(hub):
    hub.a_backup(NAME)
    hub.rule("docker", has=["exec", "psql", "pos_try"], like="count.* FROM ops", out="0\n")
    done = hub.hubctl("backup", "try")
    assert done.returncode == 1 and "holds no orders" in done.stderr


def test_a_new_hubs_backup_with_no_orders_yet_is_whole(hub):
    hub.a_backup(NAME)
    hub.rule("docker", has=["exec", "psql"], like="count.* FROM ops", out="0\n")
    assert hub.hubctl("backup", "try").returncode == 0


def test_a_disk_with_no_room_for_a_second_copy_is_not_filled(hub):
    hub.a_backup(NAME)
    hub.rule("df", out="Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/sda1 9 9 700000 90% /\n")
    done = hub.hubctl("backup", "try")
    assert done.returncode == 2 and "the disk has not the room" in done.stderr
    assert not any("CREATE DATABASE" in line for line in hub.asked("docker")) and tried(hub) == ""


def test_a_backup_can_be_named(hub):
    hub.a_backup(NAME)
    hub.a_backup("pos-20261201-034100.sql.gz")
    assert "pos-20261201-034100.sql.gz was put into" in hub.hubctl("backup", "try", "pos-20261201-034100.sql.gz").stdout
    assert hub.hubctl("backup", "try", "pos-1999.sql.gz").returncode == 1


def night(hub: Hub):
    return hub.hubctl("backup", POS_BACKUP_TRY_DAYS="7")


def test_the_nights_backup_is_tried_out_once_a_week(hub):
    assert night(hub).returncode == 0
    assert tried(hub).endswith(" ok\n")
    hub.forget()
    assert night(hub).returncode == 0
    assert not any("pos_try" in line for line in hub.asked("docker"))
    week = time.time() - 7.1 * 86400
    os.utime(hub.backups / "tried", (week, week))
    assert night(hub).returncode == 0
    assert any("pos_try" in line for line in hub.asked("docker"))


def test_one_that_failed_is_tried_again_the_next_night(hub):
    hub.rule("docker", has=["psql", "-d", "pos_try", "--single-transaction"], code=3, times=1)
    assert night(hub).returncode == 1  # the night's unit fails, and the backup is there all the same
    assert hub.backup_files() and tried(hub).endswith(" failed\n")
    assert night(hub).returncode == 0 and tried(hub).endswith(" ok\n")


def test_a_night_with_no_room_to_try_is_a_good_night(hub):
    hub.rule("df", out="Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/sda1 9 9 700000 90% /\n")
    assert night(hub).returncode == 0


def test_a_backup_made_by_hand_or_before_an_update_is_not_tried_out(hub):
    assert hub.hubctl("backup").returncode == 0
    assert not any("pos_try" in line for line in hub.asked("docker"))


def test_the_night_says_how_often(hub):
    hub.hubctl("backup", "nightly", "on")
    service = (hub.root / "etc/systemd/system/pos-backup.service").read_text()
    assert "\nEnvironment=POS_BACKUP_TRY_DAYS=7\n" in service
    # an older hubctl, after a way back, still understands what the unit asks of it
    assert "\nExecStart=/usr/local/bin/hubctl backup\n" in service


def test_what_was_tried_is_no_backup(hub):
    hub.a_backup(NAME)
    hub.hubctl("backup", "try")
    assert "tried" not in hub.hubctl("backup", "list").stdout
