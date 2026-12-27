"""The clock of a hub that is a virtual machine (docs/hub-operations.md, "The clock").

Such a machine's clock stands still while the computer under it sleeps, and goes on behind by as long as that
was. Tried on a real one (December 2026, Ubuntu 24.04 with chrony as a hub has it): two minutes asleep, and
the servers' answers below are what its chrony had heard afterwards, while its own word was still that the clock
was right to a millionth of a second."""

from __future__ import annotations

import fcntl
import json
import re

import pytest

from .rig import Hub

BEHIND = """\
^,~,10.9.0.1,3,6,77,2,-120.020072937,-120.020072937,0.000426614
^,~,10.9.0.2,3,6,77,1,-120.020545959,-120.020545959,0.000289959
^,~,10.9.0.3,3,6,77,2,-120.020446777,-120.020446777,0.000166330
^,~,10.9.0.4,3,6,77,1,-120.020439148,-120.020439148,0.000241934
"""
RIGHT = """\
^,-,10.9.0.1,3,6,17,2,0.000032564,0.000032564,0.000426614
^,-,10.9.0.2,3,6,17,1,-0.000129915,-0.000129915,0.000289959
^,*,10.9.0.3,3,6,17,2,-0.000004335,-0.000082145,0.000166330
^,-,10.9.0.4,3,6,17,1,0.000056020,0.000056020,0.000241934
"""


@pytest.fixture(autouse=True)
def well(hub: Hub) -> None:
    hub.a_backup("pos-20261224-034100.sql.gz", days_old=0.3)


def servers_say(hub: Hub, said: str, *, after_the_step: str = RIGHT) -> None:
    hub.rule("chronyc", has=["sources"], out=after_the_step)
    hub.rule("chronyc", has=["sources"], out=said, times=1)


def looks(hub: Hub) -> list[str]:
    """A minute's look; what it wrote down, without the times."""
    done = hub.hubctl("watch", "run")
    assert done.returncode == 0, done.stderr
    log = hub.home / "watch.log"
    return [line[18:] for line in log.read_text().splitlines()] if log.exists() else []


def steps(hub: Hub) -> list[str]:
    """What chrony was told to do, the questions to it left out."""
    return [line for line in hub.asked("chronyc") if not line.startswith("chronyc -c ")]


def test_a_clock_that_stood_still_is_put_right_within_the_minute(hub):
    servers_say(hub, BEHIND)
    assert looks(hub) == [
        "This machine's clock was 120 seconds behind and has been put right. It stands still while the computer "
        "this virtual machine runs on sleeps."
    ]
    assert steps(hub) == [
        "chronyc burst 1/1",
        "chronyc -m reset sources burst 3/5",
        "chronyc makestep",
        "chronyc burst 1/1",
    ], "what it learned before the sleep is forgotten, the servers are asked anew, and the clock is stepped"


def test_a_clock_chrony_has_begun_to_bend_is_set_too(hub):
    """Once chrony believes its servers it says of each that it agrees, and what is left to bend in its own
    word: here 111 of the 120 seconds, a second in twelve at the most."""
    tracking = "0A090003,10.9.0.3,4,1798386485.2,{},-0.000009629,36.006,-0.118,0.005,1.720,0.0014,0.0002,64.7,Normal\n"
    hub.rule("chronyc", has=["tracking"], out=tracking.format("0.000000158"))
    hub.rule("chronyc", has=["tracking"], out=tracking.format("111.815513611"), times=1)
    servers_say(hub, RIGHT)
    assert "112 seconds behind and has been put right" in looks(hub)[0]
    assert "chronyc makestep" in steps(hub)


def test_a_clock_that_is_right_is_left_alone(hub):
    servers_say(hub, RIGHT)
    assert looks(hub) == []
    assert steps(hub) == ["chronyc burst 1/1"], "the servers are asked, and that is all"


def test_a_machine_that_is_no_virtual_one_asks_nobody_every_minute(hub):
    """A mini PC's clock runs while it is on; the time servers of the internet are not asked more than need be."""
    hub.rule("systemd-detect-virt", code=1)
    servers_say(hub, BEHIND)
    assert looks(hub) == [] and hub.asked("chronyc") == []


@pytest.mark.parametrize(
    ("said", "why"),
    [
        ("", "nobody answers: no internet"),
        (BEHIND.replace(",77,", ",0,"), "servers that never answered"),
        (re.sub(r",[12],-", ",640,-", BEHIND), "what they said ten minutes ago is from before the last step"),
        (RIGHT + "^,x,10.9.0.5,3,6,77,1,-3600.1,-3600.1,0.0002\n", "one of five is wrong itself"),
        ("".join(BEHIND.splitlines(True)[:2] + RIGHT.splitlines(True)[:2]), "two say so and two do not"),
        (BEHIND.replace("-120.02", "-1.42"), "a second and a half is chrony's to bend"),
    ],
)
def test_the_clock_is_stepped_on_the_word_of_most_of_those_who_answer_now(hub, said, why):
    servers_say(hub, said)
    assert looks(hub) == [], why
    assert "chronyc makestep" not in hub.asked("chronyc"), why


def test_a_clock_that_is_ahead_is_set_back_and_nobody_slept(hub):
    servers_say(hub, BEHIND.replace(",-120", ",300"))
    [said] = looks(hub)
    assert said == "This machine's clock was 300 seconds ahead and has been put right."
    assert not (hub.home / "watch.again").exists()


def test_a_manager_is_told_that_the_machine_slept_and_for_how_long(hub):
    """The hub was away all the while and nothing on it can have noticed (the note the app reads)."""
    servers_say(hub, BEHIND.replace("-120.02", "-7260.02"))
    looks(hub)
    note = json.loads((hub.home / "machine" / "state.json").read_text())
    [start] = note["again"]
    assert (start["away"], start["why"]) == (121, "asleep")
    assert abs(start["at"] - note["at"]) <= 5


def test_a_few_seconds_are_put_right_and_are_no_sleep(hub):
    servers_say(hub, BEHIND.replace("-120.02", "-9.02"))
    assert "9 seconds behind" in looks(hub)[0]
    assert not (hub.home / "watch.again").exists()


def test_a_clock_that_cannot_be_put_right_is_said_once_a_day_and_tried_every_minute(hub):
    hub.rule("chronyc", has=["sources"], out=BEHIND)
    for _ in range(3):
        said = looks(hub)
    assert said == [
        "This machine's clock is out by 120 seconds and could not be put right: chronyc sources says what the time "
        "servers say."
    ]
    assert hub.asked("chronyc").count("chronyc makestep") == 3
    assert not (hub.home / "watch.again").exists()


@pytest.mark.parametrize("missing", ["chronyc", "systemd-detect-virt"])
def test_a_machine_without_the_program_is_watched_all_the_same(hub, missing):
    servers_say(hub, BEHIND)
    hub.rule(missing, code=127)
    assert looks(hub) == []
    assert (hub.home / "machine" / "state.json").exists(), "the rest of the minute's look went on"


def test_an_api_that_is_down_is_started_all_the_same(hub):
    """The machine wakes with a clock that is behind and a hub that does not answer: both are seen to."""
    hub.rule("curl", like=r"127\.0\.0\.1:8000/health", code=7)
    servers_say(hub, BEHIND)
    for _ in range(3):
        looks(hub)
    assert any(" up -d --no-recreate" in line for line in hub.asked("docker"))


def test_the_status_says_what_the_time_servers_say(hub):
    """(chrony's own word was "0.000000 seconds slow" while they said two minutes)"""
    own = "Stratum         : 4\nSystem time     : 0.000000076 seconds slow of NTP time\n"
    hub.rule("chronyc", like="^tracking$", out=own)
    hub.rule("chronyc", has=["sources"], out=RIGHT)
    right = "time: Stratum 4; System time 0.000000076 seconds slow of NTP time; "
    assert right + "\n" in hub.hubctl("status").stdout
    hub.rule("chronyc", has=["sources"], out=BEHIND)
    assert right + "OUT BY 120 SECONDS, say the time servers\n" in hub.hubctl("status").stdout


def test_while_an_update_is_at_work_the_clock_is_let_be(hub):
    """(as everything else of the watch: test_watch.py)"""
    servers_say(hub, BEHIND)
    (hub.root / "run").mkdir(exist_ok=True)
    with (hub.root / "run" / "pos-hubctl.lock").open("w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        assert looks(hub) == []
    assert hub.asked("chronyc") == []
