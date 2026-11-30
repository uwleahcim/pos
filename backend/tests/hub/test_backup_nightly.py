"""`hubctl backup nightly on|off|status`: a backup every night without anybody asking, as a systemd timer."""

from __future__ import annotations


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
