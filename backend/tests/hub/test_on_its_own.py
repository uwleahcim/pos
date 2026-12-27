"""An update, a way back and a restore run as a service of the machine's own, and the terminal only shows what
they say (docs/hub-operations.md, "Updating").

Before, they ran in the terminal. A laptop's lid closed while a new version was being waited for ended hubctl
there, before it could go back to the version that worked."""

from __future__ import annotations

import contextlib
import fcntl
import os
import signal
import subprocess
import threading
import time
from collections.abc import Iterator
from pathlib import Path

import pytest

from .rig import HUB, Hub, mode


@pytest.fixture
def machine(hub: Hub) -> Iterator[Hub]:
    hub.a_systemd()
    hub.a_docker_that_forgets(local="sha256:old")
    yield hub
    # What a test that failed half way left running: it was made to go on by itself, and would for good.
    for one in (*windows, *([int(pid.read_text())] if (pid := hub.rig / "unit.pid").exists() else [])):
        with contextlib.suppress(ProcessLookupError):
            os.killpg(one, signal.SIGKILL)
    windows.clear()


windows: list[int] = []  # the terminals this test opened, each a group of processes of its own


def until(there, seconds: float = 30) -> None:
    end = time.monotonic() + seconds
    while not there():
        assert time.monotonic() < end, "it did not come to that"
        time.sleep(0.02)


def in_a_terminal(hub: Hub, *args: str) -> subprocess.Popen:
    """hubctl as somebody types it at a terminal, which can be closed."""
    window = subprocess.Popen(
        # (a run of the tests that was itself told to outlive its terminal, `nohup`, would hand that on)
        ["env", "--default-signal=HUP,INT", "bash", str(HUB / "hubctl"), *args],
        env=hub.environ(),
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        start_new_session=True,
    )
    windows.append(window.pid)
    return window


def a_long_build(hub: Hub) -> Path:
    """The build goes on until this file is there."""
    go = hub.rig / "go"
    hub.rule("docker", has=["build"], run=f'until [[ -e "{go}" ]]; do /bin/sleep 0.02; done', times=1)
    return go


def ended(hub: Hub) -> str:
    file = hub.home / "hubctl.ended"
    return file.read_text().strip() if file.exists() else ""


def test_an_update_runs_beside_the_terminal_and_says_there_what_it_says(machine):
    done = machine.hubctl("update")
    assert done.returncode == 0, done.stdout + done.stderr
    assert "The database was backed up first" in done.stdout  # the first half, in the terminal
    assert "the API is up" in done.stdout  # and the second, in the service
    (asked,) = machine.asked("systemd-run")
    assert "--unit=pos-hubctl" in asked and asked.endswith("hubctl update --finish")
    assert mode(machine.home / "hubctl.log") == "0o600"
    assert "last: hubctl update ended well" in machine.hubctl("status").stdout


def test_what_was_known_before_the_update_is_handed_over(machine):
    machine.rule("git", has=["rev-parse", "HEAD"], out="2222222bbbb\n")
    machine.rule("git", has=["rev-parse", "HEAD"], out="1111111aaaa\n", times=1)
    done = machine.hubctl("update")
    assert "Updated (1111111 to 2222222)" in done.stdout
    assert (machine.home / "previous-commit").read_text().strip() == "1111111aaaa"


def test_an_update_ends_well_though_the_terminal_is_closed_on_it(machine):
    go = a_long_build(machine)
    terminal = in_a_terminal(machine, "update")
    until(lambda: machine.asked("docker", "build"))
    os.killpg(terminal.pid, signal.SIGHUP)
    terminal.wait(timeout=10)
    assert not machine.asked("docker", "up")
    go.touch()
    until(lambda: ended(machine))
    assert ended(machine) == "0"
    assert machine.asked("docker", "up") and "the API is up" in (machine.home / "hubctl.log").read_text()


def test_a_version_that_does_not_come_up_is_undone_though_the_terminal_is_closed(machine):
    """What a closed laptop used to leave: a hub that is down on a version that does not start."""
    go = a_long_build(machine)
    # it never answers on the new version, and does on the one before
    works = 'grep -qx sha256:old "$POS_RIG/images/pos-backend:local" || exit 7'
    machine.rule("curl", like=r"127\.0\.0\.1:8000/health", run=works)
    machine.rule("docker", has=["build"], run='echo sha256:new > "$POS_RIG/images/pos-backend:local"')
    machine.rule(
        "docker",
        has=["build"],
        run=f'until [[ -e "{go}" ]]; do /bin/sleep 0.02; done; echo sha256:new > "$POS_RIG/images/pos-backend:local"',
    )
    terminal = in_a_terminal(machine, "update")
    until(lambda: machine.asked("docker", "build"))
    os.killpg(terminal.pid, signal.SIGHUP)
    terminal.wait(timeout=10)
    go.touch()
    until(lambda: ended(machine))
    assert ended(machine) == "1"
    assert machine.images()["pos-backend:local"] == "sha256:old"
    assert "The hub went back to the version before" in (machine.home / "hubctl.log").read_text()
    assert "last: hubctl update ended with TROUBLE" in machine.hubctl("status").stdout


def test_ctrl_c_ends_the_window_and_not_the_update(machine):
    go = a_long_build(machine)
    terminal = in_a_terminal(machine, "update")
    until(lambda: machine.asked("docker", "build"))
    os.killpg(terminal.pid, signal.SIGINT)
    said, _ = terminal.communicate(timeout=10)
    assert "It goes on without this window" in said and terminal.returncode == 130
    assert "at work: hubctl update" in machine.hubctl("status").stdout
    go.touch()
    until(lambda: ended(machine))
    assert ended(machine) == "0"


@pytest.mark.parametrize("words", [["update"], ["rollback"]])
def test_asked_for_again_it_shows_the_one_that_is_at_work(machine, words):
    go = a_long_build(machine)
    if words == ["rollback"]:
        (machine.home / "previous-commit").write_text("1111111aaaa\n")
        (machine.rig / "images" / "pos-backend:previous").write_text("sha256:older\n")
    first = in_a_terminal(machine, "update")
    until(lambda: machine.asked("docker", "build"))
    machine.forget()
    again = in_a_terminal(machine, *words)
    assert "still at what was asked of it before (hubctl update)" in again.stdout.readline()
    go.touch()
    said, _ = again.communicate(timeout=30)
    assert "the API is up" in said and again.returncode == 0
    first.communicate(timeout=30)
    assert first.returncode == 0
    assert not machine.asked("systemd-run") and not machine.asked("git", "fetch")


def test_one_that_is_cut_short_says_so(machine):
    a_long_build(machine)
    terminal = in_a_terminal(machine, "update")
    until(lambda: machine.asked("docker", "build"))
    os.killpg(int((machine.rig / "unit.pid").read_text()), signal.SIGKILL)
    said, _ = terminal.communicate(timeout=10)
    assert "It was CUT SHORT" in said and terminal.returncode == 1
    assert "last: hubctl update was CUT SHORT" in machine.hubctl("status").stdout


def test_a_machine_that_makes_no_service_of_it_updates_in_the_terminal_as_before(machine):
    machine.rule("systemd-run", code=1)
    done = machine.hubctl("update")
    assert done.returncode == 0 and "the API is up" in done.stdout


def test_a_way_back_runs_beside_the_terminal_too(machine):
    (machine.home / "previous-commit").write_text("1111111aaaa\n")
    (machine.rig / "images" / "pos-backend:previous").write_text("sha256:older\n")
    done = machine.hubctl("rollback")
    assert done.returncode == 0, done.stdout + done.stderr
    (asked,) = machine.asked("systemd-run")
    assert asked.endswith("hubctl rollback") and machine.images()["pos-backend:local"] == "sha256:older"


def test_a_restore_asks_first_and_then_runs_beside_the_terminal(machine):
    file = machine.a_backup("pos-20261224-034100.sql.gz")
    refused = machine.hubctl("restore", "latest", input="n\n")
    assert refused.returncode == 1 and not machine.asked("systemd-run")
    done = machine.hubctl("restore", "latest", input="y\n")
    assert done.returncode == 0, done.stdout + done.stderr
    assert "The hub runs on pos-20261224-034100.sql.gz." in done.stdout
    (asked,) = machine.asked("systemd-run")
    assert asked.endswith(f"hubctl restore {file} --yes")
    assert f"last: hubctl restore {file} ended well" in machine.hubctl("status").stdout


def test_an_update_waits_for_the_watch_to_take_its_hands_off(machine):
    (machine.root / "run").mkdir(exist_ok=True)
    with (machine.root / "run" / "pos-hubctl.lock").open("w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        terminal = in_a_terminal(machine, "update")
        until(lambda: machine.asked("flock", "-w"))  # it says so, and waits
        assert "waiting for it to end" in (machine.home / "hubctl.log").read_text()
        assert not machine.asked("docker", "build")
        threading.Timer(0.2, fcntl.flock, (lock, fcntl.LOCK_UN)).start()
        said, _ = terminal.communicate(timeout=30)
    assert terminal.returncode == 0 and "the API is up" in said
