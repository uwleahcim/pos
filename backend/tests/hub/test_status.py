"""`hubctl status` when something is wrong: why the API is down, what it said last, and what the hub was doing
(docs/hub-operations.md, "When the hub does not answer"). And `hubctl restart`."""

from __future__ import annotations

from datetime import UTC, datetime, timedelta

import pytest

from .rig import Hub

HEALTH = r"127\.0\.0\.1:8000/health"


def down(hub: Hub, state: str) -> None:
    hub.rule("curl", like=HEALTH, code=7)
    hub.rule("docker", has=["ps", "-aq", "api"], out="c0ffee\n")
    hub.rule("docker", has=["inspect"], like="c0ffee", out=state + "\n")


def since(**ago: int) -> str:
    return (datetime.now(UTC) - timedelta(**ago)).strftime("%Y-%m-%dT%H:%M:%S.123456789Z")


@pytest.mark.parametrize(
    ("state", "says"),
    [
        ("exited|1|0|false|{ago}|", "down: the API stopped (exit code 1)"),
        ("exited|137|0|true|{ago}|", "down: the API stopped (exit code 137); it had run out of memory"),
        ("restarting|1|41|false|{ago}|", "down: the API stops again each time it starts (exit code 1, 41 starts)"),
        ("created|0|0|false|0001-01-01T00:00:00Z|no space left", "never started; Docker says: no space left"),
        ("running|0|0|false|{ago}|", "and does not answer"),
        ("running|0|0|false|{now}|", "down: it started less than a minute ago; ask again in a moment"),
    ],
)
def test_status_says_why_the_api_is_down(hub, state, says):
    down(hub, state.format(ago=since(hours=2), now=since(seconds=5)))
    hub.rule("docker", has=["logs", "api"], out="ValueError: a key that cannot be read\n")
    done = hub.hubctl("status")
    assert done.returncode == 0, done.stderr
    assert says in done.stdout
    assert ("| ValueError: a key that cannot be read" in done.stdout) == ("{now}" not in state)
    assert "backup:" in done.stdout  # and the rest of it is said as well


def test_what_a_service_said_is_shown_with_the_hubs_own_time(hub):
    """Docker keeps the time beside every line, in UTC, and the services' lines carry none."""
    said = (
        'api-1  | 2026-12-26T17:42:07.123456789Z INFO:     10.27.1.9:5 - "GET /health HTTP/1.1" 200 OK\n'
        "2026-12-26T17:42:08.1Z KeyError: this | that\n"
        "a line with no time\n"
    )
    hub.rule("docker", has=["logs", "--timestamps"], out=said)
    done = hub.hubctl("logs", "api", TZ="America/New_York")
    assert done.stdout.splitlines() == [
        'api-1  | 12-26 12:42:07 INFO:     10.27.1.9:5 - "GET /health HTTP/1.1" 200 OK',
        "12-26 12:42:08 KeyError: this | that",
        "a line with no time",
    ]
    (asked,) = hub.asked("docker")
    assert asked.endswith("logs --timestamps -f --tail=200 api")
    down(hub, f"exited|1|0|false|{since(hours=2)}|")
    assert "| 12-26 12:42:08 KeyError: this | that" in hub.hubctl("status", TZ="America/New_York").stdout


def test_a_service_there_is_not_is_said(hub):
    hub.rule("docker", has=["logs"], err="no such service: apii\n", code=1)
    done = hub.hubctl("logs", "apii")
    assert done.returncode == 1 and "no such service: apii" in done.stderr


def test_a_hub_with_no_api_container_is_said_to_have_none(hub):
    hub.rule("curl", like=HEALTH, code=7)
    assert "down: the hub has no API container" in hub.hubctl("status").stdout


def test_status_is_not_kept_waiting_by_an_api_that_hangs(hub):
    """Every question it asks of the API gives up by itself."""
    hub.hubctl("status")
    asked = [line for line in hub.asked("curl") if "127.0.0.1:8000" in line]
    assert len(asked) >= 4 and all("--max-time" in line for line in asked)


def test_status_shows_the_services_that_do_not_run_too(hub):
    hub.hubctl("status")
    assert any(line.endswith("docker-compose.yml ps -a") for line in hub.asked("docker"))


def test_status_says_whether_the_hub_is_watched(hub):
    assert "watch: on; it has had nothing to write down" in hub.hubctl("status").stdout
    (hub.home / "watch.log").write_text("2026-12-19 07:02  The hub answers again, after 9 minutes.\n")
    assert "watch: on; last: 2026-12-19 07:02  The hub answers again, after 9 minutes." in hub.hubctl("status").stdout
    hub.rule("systemctl", has=["is-enabled"], code=1)
    assert "watch: OFF" in hub.hubctl("status").stdout


def started(hub: Hub) -> list[str]:
    asked = [line.partition("docker-compose.yml ")[2] for line in hub.asked("docker")]
    return [line for line in asked if not line.startswith("ps ")]


@pytest.mark.parametrize(("words", "service"), [(["restart"], "api"), (["restart", "tunnel"], "tunnel")])
def test_a_restart_starts_what_is_missing_and_one_service_again(hub, words, service):
    """Before, it started every service again, the database under a hub at work among them, and never started
    one that was not there."""
    hub.rule("docker", has=["ps", "-aq", service], out="c0ffee\n")
    assert hub.hubctl(*words).returncode == 0
    assert started(hub) == ["up -d", f"restart {service}"]


def test_a_service_made_anew_for_a_changed_setting_is_not_started_twice(hub):
    hub.rule("docker", has=["ps", "-aq", "api"], out="n3w\n")
    hub.rule("docker", has=["ps", "-aq", "api"], out="0ld\n", times=1)
    assert hub.hubctl("restart").returncode == 0
    assert started(hub) == ["up -d"]
