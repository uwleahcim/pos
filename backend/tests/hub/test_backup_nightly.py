"""`hubctl backup nightly on|off|status`: a backup every night without anybody asking, as a systemd timer."""

from __future__ import annotations

from .rig import DUMP, read_gz


def units(hub):
    return hub.root / "etc/systemd/system/pos-backup.service", hub.root / "etc/systemd/system/pos-backup.timer"


def test_turned_on_the_hub_backs_up_every_night(hub):
    done = hub.hubctl("backup", "nightly", "on")
    assert done.returncode == 0, done.stderr
    service, timer = units(hub)
    assert "ExecStart=/usr/local/bin/hubctl backup" in service.read_text()
    assert "Type=oneshot" in service.read_text()
    told = timer.read_text()
    assert "OnCalendar=*-*-* 03:40:00" in told
    assert "Persistent=true" in told  # a hub that was off at that hour backs up when it is on again
    assert "WantedBy=timers.target" in told
    assert hub.asked("systemctl") == ["systemctl daemon-reload", "systemctl enable --now pos-backup.timer"]
    assert "every night" in done.stdout


def test_turned_on_a_second_time_it_is_on_as_before(hub):
    """Ubuntu 25.10 and later have another `install`, which cannot copy a pipe over a file that is there: asked
    a second time, this stopped at the unit it had written the first time."""
    assert hub.hubctl("backup", "nightly", "on").returncode == 0
    service, timer = units(hub)
    service.write_text("an older hubctl's\n")
    done = hub.hubctl("backup", "nightly", "on")
    assert done.returncode == 0, done.stderr
    assert "ExecStart=/usr/local/bin/hubctl backup" in service.read_text()
    assert "OnCalendar=*-*-* 03:40:00" in timer.read_text()
    assert sorted(unit.name for unit in service.parent.iterdir()) == [service.name, timer.name]  # nothing left over


def test_turned_off_it_stops_and_the_backups_stay(hub):
    kept = hub.a_backup("pos-20261129-034100.sql.gz")
    hub.hubctl("backup", "nightly", "on")
    hub.forget()
    done = hub.hubctl("backup", "nightly", "off")
    assert done.returncode == 0, done.stderr
    assert hub.asked("systemctl") == ["systemctl disable --now pos-backup.timer", "systemctl daemon-reload"]
    assert not any(unit.exists() for unit in units(hub))
    assert kept.exists()


def test_status_says_whether_it_is_on_and_what_the_newest_backup_is(hub):
    hub.rule("systemctl", has=["is-enabled"], code=1)
    assert "off" in hub.hubctl("backup", "nightly", "status").stdout
    hub.a_backup("pos-20261129-034100.sql.gz")
    hub.rule("systemctl", has=["is-enabled"], code=0)
    hub.rule("systemctl", has=["is-failed"], code=1)
    said = hub.hubctl("backup", "nightly", "status").stdout
    assert "on" in said and "pos-20261129-034100.sql.gz" in said


def test_a_night_whose_backup_failed_is_said(hub):
    hub.rule("systemctl", has=["is-enabled"], code=0)
    hub.rule("systemctl", has=["is-failed"], code=0)
    said = hub.hubctl("backup", "nightly", "status").stdout
    assert "FAILED" in said and "journalctl -u pos-backup" in said


def a_database_that_is_starting(hub, *, up_after: int | None) -> None:
    """The machine has just started: Docker is up and PostgreSQL is not yet. It takes no connection, and gives
    no dump, until it was asked `up_after` times whether it is ready (never, with None)."""
    (hub.rig / "dump.sql").write_text(DUMP)
    asked, up = hub.rig / "asked", hub.rig / "db-is-up"
    count = f'n=$(cat "{asked}" 2> /dev/null || echo 0); echo $((n + 1)) > "{asked}"'
    ready = "false" if up_after is None else f'[ "$n" -ge {up_after} ] && : > "{up}"'
    hub.rule("docker", has=["exec", "pg_isready"], run=f"{count}; {ready}")
    hub.rule("docker", has=["exec", "pg_dump"], run=f'[ -e "{up}" ] && cat "{hub.rig / "dump.sql"}"')


def test_the_units_backup_waits_for_a_database_that_is_still_starting(hub):
    """`Persistent=true` runs the backup a hub missed while it was off as soon as the machine is on again:
    after Docker, which is before PostgreSQL takes connections. That night's backup failed, every time."""
    assert hub.hubctl("backup", "nightly", "on").returncode == 0
    service, _ = units(hub)
    (wait,) = [line for line in service.read_text().splitlines() if line.startswith("Environment=POS_DB_WAIT=")]
    seconds = wait.rpartition("=")[2]
    assert 60 <= int(seconds) <= 600
    a_database_that_is_starting(hub, up_after=2)
    hub.forget()
    done = hub.hubctl("backup", POS_DB_WAIT=seconds)  # as the unit runs it
    assert done.returncode == 0, done.stderr
    (backup,) = hub.backup_files()
    assert read_gz(backup) == DUMP
    order = hub.asked()
    assert len(hub.asked("docker", "pg_isready")) == 3 and len(hub.asked("sleep")) == 2
    asked_last = max(i for i, line in enumerate(order) if "pg_isready" in line)
    assert asked_last < order.index(hub.asked("docker", "pg_dump")[0])


def test_a_database_that_never_comes_up_is_not_waited_for_all_night(hub):
    a_database_that_is_starting(hub, up_after=None)
    done = hub.hubctl("backup", POS_DB_WAIT="4")
    assert done.returncode != 0 and "no backup was made" in done.stderr and "4 seconds" in done.stderr
    assert len(hub.asked("docker", "pg_isready")) == 4 and hub.asked("docker", "pg_dump") == []
    assert hub.backup_files() == []


def test_a_backup_asked_for_by_hand_says_at_once_that_the_database_is_down(hub):
    """Nobody at the terminal waits minutes to be told (and `hubctl update` starts with a backup)."""
    a_database_that_is_starting(hub, up_after=None)
    done = hub.hubctl("backup")
    assert done.returncode != 0 and "no backup was made" in done.stderr
    assert hub.asked("docker", "pg_isready") == [] and hub.asked("sleep") == []
