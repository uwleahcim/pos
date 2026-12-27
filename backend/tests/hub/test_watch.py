"""`hubctl watch`: the hub is looked at every minute, and started again when it does not answer
(docs/hub-operations.md, "The watch").

Docker starts a service again that ended by itself. It does not start one that never started, one that hangs or
one that an interrupted command left stopped, and it tells nobody: on 2026-12-19 a hub stood like that all
morning."""

from __future__ import annotations

import fcntl
import re
from datetime import UTC, datetime, timedelta

import pytest

from .rig import Hub, mode

MUTE = 7  # how curl ends when nobody answers
CANNOT = 22  # and when it is told "503", asked with -f


@pytest.fixture(autouse=True)
def last_nights_backup(hub: Hub) -> None:
    hub.a_backup("pos-20261224-034100.sql.gz", days_old=0.3)


def health(hub: Hub, code: int) -> None:
    hub.rule("curl", like=r"127\.0\.0\.1:8000/health", code=code)


def stands(hub: Hub, status: str, *, minutes: int = 30, exit_code: int = 0, starts: int = 0, error: str = "") -> None:
    """How Docker says the API's container stands."""
    since = (datetime.now(UTC) - timedelta(minutes=minutes)).strftime("%Y-%m-%dT%H:%M:%S.123456789Z")
    hub.rule("docker", has=["ps", "-aq", "api"], out="c0ffee\n")
    hub.rule("docker", has=["inspect"], like="c0ffee", out=f"{status}|{exit_code}|{starts}|false|{since}|{error}\n")


def looks(hub: Hub, times: int) -> None:
    for _ in range(times):
        done = hub.hubctl("watch", "run")
        assert done.returncode == 0, done.stderr


def written(hub: Hub) -> list[str]:
    """What the watch wrote down, without the times."""
    log = hub.home / "watch.log"
    lines = log.read_text().splitlines() if log.exists() else []
    assert all(re.match(r"\d{4}-\d\d-\d\d \d\d:\d\d  \S", line) for line in lines), lines
    return [line[18:] for line in lines]


def started(hub: Hub) -> list[str]:
    """What the watch had Docker start."""
    return [
        line.partition("docker-compose.yml ")[2] for line in hub.asked("docker") if " up " in line or " restart" in line
    ]


# A hub that is well ------------------------------------------------------------------------------------------


def test_a_hub_that_answers_is_left_alone_and_nothing_is_written(hub):
    looks(hub, 3)
    assert hub.asked("docker") == [] and written(hub) == []
    (asked, *_) = hub.asked("curl")
    assert "--max-time" in asked  # a hub that hangs is no reason for the watch to hang


def test_a_start_that_takes_a_minute_or_two_is_no_trouble(hub):
    health(hub, MUTE)
    looks(hub, 2)
    assert hub.asked("docker") == [] and written(hub) == []
    health(hub, 0)
    looks(hub, 1)
    health(hub, MUTE)
    looks(hub, 2)  # counted from the start again: it answered in between
    assert hub.asked("docker") == [] and written(hub) == []


# One that is not ---------------------------------------------------------------------------------------------


@pytest.mark.parametrize(
    ("status", "said"),
    [
        ("exited", "the API stopped (exit code 137)"),
        ("created", "the API's container was made and never started"),
        ("restarting", "the API stops again each time it starts (exit code 137, 41 starts)"),
    ],
)
def test_after_three_minutes_what_does_not_run_is_started_and_it_is_written_down(hub, status, said):
    health(hub, MUTE)
    stands(hub, status, exit_code=137, starts=41)
    hub.rule("docker", has=["logs", "api"], out="ValueError: the last words\n")
    looks(hub, 3)
    assert started(hub) == ["up -d --no-recreate"]
    assert written(hub) == [f"The hub has not answered for 3 minutes: {said}. Starting whatever does not run."]
    assert mode(hub.home / "watch.log") == "0o600"
    # what it said last is kept from before anything was started: a new container has a new log
    assert "the last words" in (hub.home / "last-words.log").read_text()
    order = hub.asked("docker")
    assert [i for i, line in enumerate(order) if " logs " in line] < [
        i for i, line in enumerate(order) if " up " in line
    ]
    health(hub, 0)
    looks(hub, 2)
    assert written(hub)[1:] == ["The hub answers again, after 3 minutes."]


def test_a_hub_with_no_api_container_at_all_gets_one(hub):
    health(hub, MUTE)
    looks(hub, 3)
    assert started(hub) == ["up -d --no-recreate"]
    assert "the hub has no API container" in written(hub)[0]


def test_what_docker_says_of_a_start_that_failed_is_written_down(hub):
    health(hub, MUTE)
    stands(hub, "created", error="port is already allocated")
    looks(hub, 3)
    assert "Docker says: port is already allocated" in written(hub)[0]


def test_a_disk_with_no_room_to_write_does_not_keep_the_hub_from_being_started(hub):
    """That is one of the days the hub stops on."""
    for name in ("watch.log", "last-words.log"):
        (hub.home / name).mkdir()  # nothing can be written there, not by root either
    health(hub, MUTE)
    stands(hub, "exited")
    looks(hub, 3)
    assert started(hub) == ["up -d --no-recreate"]
    assert any("has not answered" in line for line in hub.asked("logger"))  # the machine's journal has it


def test_it_tries_again_every_five_minutes_and_writes_it_down_once_an_hour(hub):
    health(hub, MUTE)
    stands(hub, "exited")
    looks(hub, 20)
    assert started(hub) == ["up -d --no-recreate"] * 4  # the 3rd, 8th, 13th and 18th minute
    assert len(written(hub)) == 1


def test_an_api_that_hangs_is_started_again_after_ten_minutes(hub):
    health(hub, MUTE)
    stands(hub, "running", minutes=45)
    looks(hub, 3)
    assert started(hub) == ["up -d --no-recreate", "restart api"]
    assert "the API runs, since" in written(hub)[0]
    assert re.fullmatch(r"The API has run for 4[45] minutes and does not answer: starting it again\.", written(hub)[1])


def test_an_api_that_has_just_started_is_given_its_time(hub):
    """After an update it may be at work on its database, for minutes. Started again and again it would never end."""
    health(hub, MUTE)
    stands(hub, "running", minutes=6)
    looks(hub, 6)
    assert "restart api" not in started(hub)


def test_an_api_that_says_its_database_is_away_is_not_started_again(hub):
    """It answers. What is missing is the database, which is started when it does not run."""
    health(hub, CANNOT)
    stands(hub, "running", minutes=45)
    looks(hub, 6)
    assert started(hub) == ["up -d --no-recreate"]
    assert "the API answers, and says it cannot work" in written(hub)[0]


def test_while_an_update_is_at_work_the_watch_keeps_its_hands_off(hub):
    health(hub, MUTE)
    stands(hub, "exited")
    (hub.root / "run").mkdir(exist_ok=True)
    with (hub.root / "run" / "pos-hubctl.lock").open("w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        looks(hub, 5)
    assert hub.asked("docker") == [] and written(hub) == []
    looks(hub, 2)  # the minutes of the update were not counted
    assert started(hub) == []


# What fills up or goes missing slowly ----------------------------------------------------------------------------


def test_a_disk_that_fills_up_is_written_down_once_a_day(hub):
    room = "Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/sda1 100 {0} 9 {0}% /\n"
    hub.rule("df", out=room.format(84))
    looks(hub, 2)
    assert written(hub) == []
    hub.rule("df", out=room.format(91))
    looks(hub, 3)
    assert len(written(hub)) == 1 and written(hub)[0].startswith("The disk is 91% full.")


@pytest.mark.parametrize(
    ("hours", "says"), [(20, None), (50, "The newest backup is 50 hours old"), (None, "There is no backup yet")]
)
def test_a_night_without_a_backup_is_written_down(hub, hours, says):
    for backup in hub.backup_files():
        backup.unlink()
    if hours is not None:
        hub.a_backup("pos-20261224-034100.sql.gz", days_old=hours / 24)
    looks(hub, 3)
    assert [line[: len(says or "")] for line in written(hub)] == ([says] if says else [])


def test_a_hub_that_makes_no_backup_by_itself_is_not_told_every_day(hub):
    hub.rule("systemctl", has=["is-enabled"], code=1)
    looks(hub, 1)
    assert written(hub) == []


def test_what_is_written_down_does_not_grow_for_ever(hub):
    log = hub.home / "watch.log"
    log.write_text("".join(f"2026-12-01 10:00  line {n}\n" for n in range(700)))
    health(hub, MUTE)
    looks(hub, 3)
    lines = log.read_text().splitlines()
    assert len(lines) == 500 and "has not answered" in lines[-1] and mode(log) == "0o600"


# On and off ----------------------------------------------------------------------------------------------------


def test_turned_on_the_machine_looks_every_minute(hub):
    for _ in range(2):  # and a second time it is on as before
        hub.forget()
        done = hub.hubctl("watch", "on")
        assert done.returncode == 0, done.stderr
        assert hub.asked("systemctl") == ["systemctl daemon-reload", "systemctl enable --now pos-watch.timer"]
    units = hub.root / "etc/systemd/system"
    service, timer = ((units / f"pos-watch.{kind}").read_text() for kind in ("service", "timer"))
    assert "ExecStart=-/usr/local/bin/hubctl watch run" in service and "Type=oneshot" in service
    assert "OnBootSec=2min" in timer and "OnUnitInactiveSec=1min" in timer and "WantedBy=timers.target" in timer


def test_turned_off_it_is_off(hub):
    hub.hubctl("watch", "on")
    hub.forget()
    assert hub.hubctl("watch", "off").returncode == 0
    assert hub.asked("systemctl") == ["systemctl disable --now pos-watch.timer", "systemctl daemon-reload"]
    assert not list((hub.root / "etc/systemd/system").glob("pos-watch.*"))


def test_the_status_says_whether_the_hub_is_watched_and_what_was_written(hub):
    assert "watch: on" in hub.hubctl("watch").stdout and "nothing down yet" in hub.hubctl("watch").stdout
    (hub.home / "watch.log").write_text("2026-12-19 07:02  The hub answers again, after 9 minutes.\n")
    assert "after 9 minutes" in hub.hubctl("watch", "status").stdout
    hub.rule("systemctl", has=["is-enabled"], code=1)
    assert "watch: off" in hub.hubctl("watch").stdout
    assert hub.hubctl("watch", "sideways").returncode == 2
