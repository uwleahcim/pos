"""infra/hub/bootstrap.sh, the pieces of it that decide something: read in as a library (sourced, it only
defines its functions) and asked one question at a time, with stand-ins for ufw, sshd and Docker."""

from __future__ import annotations

import json
import subprocess

import pytest

from .rig import HUB, mode


def ask(hub, line: str, **env: str) -> subprocess.CompletedProcess:
    """One line of shell with bootstrap.sh's functions at hand."""
    return subprocess.run(
        ["bash", "-c", f'set -euo pipefail; source "{HUB}/bootstrap.sh"; {line}'],
        env=hub.environ(**env),
        capture_output=True,
        text=True,
        timeout=60,
        check=False,
    )


@pytest.mark.parametrize("name", ["pos-hub1", "hub2", "winchester-hub-12", "a"])
def test_a_hub_is_named_as_a_machine_is(hub, name):
    assert ask(hub, f"valid_name '{name}'").returncode == 0


NO_NAMES = ["", "pos hub", "pos_hub", "Pos-Hub1", "-hub", "hub-", "hub/1", "hub1;id", "hub&", "h" * 64, "hub\\n1"]


@pytest.mark.parametrize("name", [*NO_NAMES, "hub.local", "$(id)"])
def test_a_name_that_would_be_read_as_something_else_is_turned_away(hub, name):
    """The name goes into /etc/hosts and the hub's own file through sed: before, a `/` or an `&` in it rewrote
    those lines into something else."""
    assert ask(hub, f"valid_name '{name}'").returncode != 0


def test_a_bad_name_stops_the_script_before_it_changes_anything(hub):
    done = hub.run("bootstrap.sh", "--name", "pos hub/1")
    assert done.returncode != 0 and "--name" in done.stderr
    assert hub.asked() == []  # nothing was asked of the machine


TIMES = {"pos-hub1": "04:30", "pos-hub2": "04:50", "pos-hub3": "05:10", "pos-hub4": "05:30", "pos-hub5": "04:30"}


@pytest.mark.parametrize(("name", "at"), [*TIMES.items(), ("hub", "04:30"), ("hub08", "05:30")])
def test_two_hubs_of_a_location_never_restart_in_the_same_minute(hub, name, at):
    """Before, every hub restarted for its updates at 04:30: a location's two hubs at once, and the location
    with them."""
    assert ask(hub, f"reboot_time '{name}'").stdout.strip() == at


@pytest.mark.parametrize("at", ["04:30", "23:59", "00:00", "never"])
def test_a_time_to_restart_is_a_time_or_never(hub, at):
    assert ask(hub, f"valid_time '{at}'").returncode == 0


@pytest.mark.parametrize("at", ["4:30", "24:00", "04:60", "soon", "", '04:30"; rm'])
def test_what_is_no_time_is_turned_away(hub, at):
    assert ask(hub, f"valid_time '{at}'").returncode != 0


def apt_conf(hub) -> str:
    return (hub.root / "etc/apt/apt.conf.d/52pos-hub").read_text()


def test_the_restart_for_updates_is_at_the_hubs_own_time_or_never(hub):
    (hub.root / "etc/apt/apt.conf.d").mkdir(parents=True)
    assert ask(hub, "updates_restart 04:50").returncode == 0
    assert 'Automatic-Reboot "true"' in apt_conf(hub) and 'Automatic-Reboot-Time "04:50"' in apt_conf(hub)
    assert ask(hub, "updates_restart never").returncode == 0
    assert 'Automatic-Reboot "false"' in apt_conf(hub) and "Reboot-Time" not in apt_conf(hub)


# --- the firewall ---------------------------------------------------------------------------------------------


def test_a_firewall_somebody_set_up_is_never_wiped(hub):
    """Before, every run began with `ufw --force reset`: run again on a hub whose owner had added rules of
    their own (a VPN, another way in for SSH), it threw them away, and could shut the owner out."""
    hub.rule("ufw", has=["status"], out="Status: active\n")
    done = ask(hub, "firewall 172.19.1.0/24 172.19.1.0/24")
    assert done.returncode == 0, done.stderr
    asked = hub.asked("ufw")
    assert not any("reset" in line or "default" in line for line in asked)
    assert "ufw allow from 172.19.1.0/24 to any port 22 proto tcp" in asked
    assert "ufw allow from 172.19.1.0/24 to any port 8000 proto tcp" in asked


def test_a_new_hubs_firewall_is_set_up_without_a_reset_too(hub):
    hub.rule("ufw", has=["status"], out="Status: inactive\n")
    assert ask(hub, "firewall 172.19.1.0/24 10.0.0.0/8").returncode == 0
    asked = hub.asked("ufw")
    assert not any("reset" in line for line in asked)
    assert "ufw default deny incoming" in asked and "ufw default allow outgoing" in asked
    assert "ufw allow from 10.0.0.0/8 to any port 22 proto tcp" in asked
    assert asked[-1] == "ufw --force enable"


# --- sshd --------------------------------------------------------------------------------------------------------


def sshd_conf(hub):
    return hub.root / "etc/ssh/sshd_config.d/10-pos-hub.conf"


def an_admin(hub, *, key: bool) -> None:
    home = hub.root / "home/mike"
    (home / ".ssh").mkdir(parents=True)
    if key:
        (home / ".ssh/authorized_keys").write_text("ssh-ed25519 AAAA mike@mac1\n")
    hub.rule("getent", has=["passwd", "mike"], out=f"mike:x:1000:1000:Mike:{home}:/bin/bash\n")
    (hub.root / "etc/ssh/sshd_config.d").mkdir(parents=True)


def test_ssh_stops_taking_passwords_once_the_admin_has_a_key_on_the_hub(hub):
    an_admin(hub, key=True)
    done = ask(hub, "sshd_keys_only mike")
    assert done.returncode == 0, done.stderr
    told = sshd_conf(hub).read_text()
    assert "PasswordAuthentication no" in told and "KbdInteractiveAuthentication no" in told
    assert "PermitRootLogin no" in told
    assert mode(sshd_conf(hub)) == "0o644"
    asked = hub.asked()
    assert asked.index("sshd -t") < asked.index("systemctl reload ssh")


def test_run_again_the_setting_for_ssh_is_written_again(hub):
    """The script is run again on a hub in use. (Ubuntu 25.10 and later have another `install`, which cannot
    copy a pipe over a file that is there: the second run stopped here.)"""
    an_admin(hub, key=True)
    assert ask(hub, "sshd_keys_only mike").returncode == 0
    sshd_conf(hub).write_text("PasswordAuthentication yes\n")
    done = ask(hub, "sshd_keys_only mike")
    assert done.returncode == 0, done.stderr
    assert "PasswordAuthentication no" in sshd_conf(hub).read_text() and mode(sshd_conf(hub)) == "0o644"
    assert [file.name for file in sshd_conf(hub).parent.iterdir()] == [sshd_conf(hub).name]  # nothing left over


def test_a_hub_whose_admin_has_no_key_keeps_its_passwords_and_says_so(hub):
    """Turning passwords off there would lock the only person out of the hub."""
    an_admin(hub, key=False)
    done = ask(hub, "sshd_keys_only mike")
    assert done.returncode == 0
    assert not sshd_conf(hub).exists() and hub.asked("systemctl") == []
    assert "still takes passwords" in done.stdout + done.stderr


def test_a_setting_sshd_cannot_read_is_taken_back_and_sshd_left_alone(hub):
    an_admin(hub, key=True)
    hub.rule("sshd", has=["-t"], code=255, err="bad configuration option\n")
    done = ask(hub, "sshd_keys_only mike")
    assert done.returncode == 0
    assert not sshd_conf(hub).exists() and hub.asked("systemctl") == []


def test_passwords_can_be_kept_on_purpose(hub):
    an_admin(hub, key=True)
    assert ask(hub, "KEEP_SSH_PASSWORDS=1; sshd_keys_only mike").returncode == 0
    assert not sshd_conf(hub).exists()


# --- Docker's logs, the hub's folders ---------------------------------------------------------------------------


def daemon_json(hub):
    return hub.root / "etc/docker/daemon.json"


def test_dockers_logs_are_cut_off_for_every_container_the_hub_ever_runs(hub):
    (hub.root / "etc/docker").mkdir(parents=True)
    assert ask(hub, "docker_logs_capped").returncode == 0
    assert json.loads(daemon_json(hub).read_text()) == {
        "log-driver": "json-file",
        "log-opts": {"max-size": "20m", "max-file": "5"},
    }
    assert hub.asked("systemctl") == ["systemctl restart docker"]


def test_what_the_owner_set_for_docker_stays(hub):
    (hub.root / "etc/docker").mkdir(parents=True)
    daemon_json(hub).write_text('{"dns": ["1.1.1.1"], "log-opts": {"max-size": "5m"}}')
    assert ask(hub, "docker_logs_capped").returncode == 0
    assert json.loads(daemon_json(hub).read_text()) == {
        "dns": ["1.1.1.1"],
        "log-driver": "json-file",
        "log-opts": {"max-size": "5m", "max-file": "5"},
    }


def test_a_docker_that_is_capped_already_is_not_restarted(hub):
    (hub.root / "etc/docker").mkdir(parents=True)
    assert ask(hub, "docker_logs_capped").returncode == 0
    hub.forget()
    assert ask(hub, "docker_logs_capped").returncode == 0
    assert hub.asked("systemctl") == []  # a restart of Docker stops the POS for a moment: never for nothing


def test_a_file_of_dockers_that_cannot_be_read_is_left_alone(hub):
    (hub.root / "etc/docker").mkdir(parents=True)
    daemon_json(hub).write_text("{ not json")
    done = ask(hub, "docker_logs_capped")
    assert done.returncode == 0 and "left as it is" in done.stdout + done.stderr
    assert daemon_json(hub).read_text() == "{ not json" and hub.asked("systemctl") == []


def test_the_folders_the_services_read_keys_from_are_the_apis_own_before_docker_can_make_them(hub):
    assert ask(hub, "hub_folders").returncode == 0
    made = hub.asked("install", "-d")
    for folder in ("apns", "pbx", "pbx-recordings"):
        assert f"install -d -m 0700 -o 10001 -g 10001 {hub.home}/{folder}" in made


def test_a_docker_whose_owner_sends_its_logs_elsewhere_is_left_alone(hub):
    """A size limit is a setting of the json-file driver: given to another driver, Docker does not start."""
    (hub.root / "etc/docker").mkdir(parents=True)
    daemon_json(hub).write_text('{"log-driver": "journald"}')
    done = ask(hub, "docker_logs_capped")
    assert done.returncode == 0 and "left as it is" in done.stdout + done.stderr
    assert json.loads(daemon_json(hub).read_text()) == {"log-driver": "journald"}
    assert hub.asked("systemctl") == []


def test_a_docker_that_does_not_start_with_the_limit_gets_its_file_back(hub):
    (hub.root / "etc/docker").mkdir(parents=True)
    daemon_json(hub).write_text('{"dns": ["1.1.1.1"]}')
    hub.rule("systemctl", has=["restart", "docker"], times=1, code=1)
    done = ask(hub, "docker_logs_capped")
    assert done.returncode == 0 and "taken back" in done.stdout + done.stderr
    assert json.loads(daemon_json(hub).read_text()) == {"dns": ["1.1.1.1"]}
    assert hub.asked("systemctl") == ["systemctl restart docker", "systemctl restart docker"]


# --- a network, as typed ---------------------------------------------------------------------------------------


@pytest.mark.parametrize(
    ("typed", "net"),
    [("172.19.1.0/24", "172.19.1.0/24"), ("172.19.1.179/24", "172.19.1.0/24"), ("10.27.1.5", "10.27.1.5/32")],
)
def test_a_network_is_taken_as_the_network_it_names(hub, typed, net):
    assert ask(hub, f"net_of '{typed}'").stdout.strip() == net


@pytest.mark.parametrize("typed", ["", "the office", "172.19.1.0/33", "172.19.1.0/24\nallow all", "fe80::/64", "1.2.3"])
def test_what_is_no_network_is_turned_away(hub, typed):
    """The network goes into the clock's settings, a file root writes: a second line in it would be a setting."""
    assert ask(hub, f"net_of '{typed}'").returncode != 0


# --- the whole run ---------------------------------------------------------------------------------------------


def a_machine(hub, *, new: bool) -> None:
    (hub.root / "etc/os-release").write_text(
        'ID=ubuntu\nVERSION_ID="24.04"\nVERSION_CODENAME=noble\nPRETTY_NAME="Ubuntu 24.04 LTS"\n'
    )
    if new:
        hub.env_file.unlink()


def test_a_new_hub_is_set_up_from_the_first_line_to_the_last(hub):
    a_machine(hub, new=True)
    hub.rule("ufw", has=["status"], out="Status: inactive\n")
    done = hub.run("bootstrap.sh", "--name", "pos-hub2", "--lan", "172.19.1.179/24", "--admin", "nobody-here")
    assert done.returncode == 0, done.stderr
    assert "still takes passwords" in done.stdout  # an admin this machine does not know has no key on it
    env = hub.env()
    assert env["POS_NODE"] == "pos-hub2" and mode(hub.env_file) == "0o600"
    assert len(env["POS_SECRET"]) == 64 and env["POS_STAFF"].startswith("o1:Owner:owner:")
    # nobody but the POS network: the hub's own firewall, and the rule where Docker heeds it
    assert "ufw allow from 172.19.1.0/24 to any port 8000 proto tcp" in hub.asked("ufw")
    assert not any("reset" in line for line in hub.asked("ufw"))
    assert env["POS_API_FROM"] == "172.19.1.0/24"
    assert any("--ctorigdstport 8000" in line and line.endswith("-j DROP") for line in hub.asked("iptables"))
    # a backup every night, a restart for updates at this hub's own time, logs that end
    assert "systemctl enable --now pos-backup.timer" in hub.asked("systemctl")
    assert 'Automatic-Reboot-Time "04:50"' in apt_conf(hub)
    assert json.loads(daemon_json(hub).read_text())["log-opts"] == {"max-size": "20m", "max-file": "5"}
    assert "allow 172.19.1.0/24" in (hub.root / "etc/chrony/conf.d/pos-hub.conf").read_text()
    # the folders are the API's before Docker starts a service that would make them root's
    asked = hub.asked()
    folders = [n for n, line in enumerate(asked) if line.startswith("install -d -m 0700 -o 10001 -g 10001")]
    up = next(n for n, line in enumerate(asked) if line.startswith("docker compose") and " up -d" in line)
    assert len(folders) == 3 and max(folders) < up
    assert "the PIN" in done.stdout  # made here, shown this once


def test_run_again_on_a_hub_in_use_it_leaves_what_is_its_owners(hub):
    """The script says it is safe to run again: the firewall's rules, Docker (never restarted for nothing), secrets,
    and who reaches the API, which is the owner's to say on a hub whose screens are already somewhere."""
    a_machine(hub, new=False)
    hub.env_file.write_text("POSTGRES_PASSWORD=0123abcd\nPOS_NODE=hub1\nPOS_SECRET=s3\nPOS_STAFF=o1:Mike:owner:4821\n")
    hub.rule("ufw", has=["status"], out="Status: active\n")
    (hub.root / "etc/docker").mkdir(parents=True)
    daemon_json(hub).write_text('{"log-driver": "json-file", "log-opts": {"max-file": "5", "max-size": "20m"}}')
    before = hub.env()
    done = hub.run("bootstrap.sh", "--name", "pos-hub1", "--lan", "172.19.1.0/24")
    assert done.returncode == 0, done.stderr
    assert hub.env() == {**before, "POS_NODE": "pos-hub1"}
    assert not any("reset" in line or "default" in line or "enable" in line for line in hub.asked("ufw"))
    assert hub.asked("iptables") == []
    assert "systemctl restart docker" not in hub.asked("systemctl")
    assert not any("pos-backup" in line for line in hub.asked("systemctl"))
    assert "hubctl firewall status" in done.stdout and "hubctl backup nightly on" in done.stdout


def test_a_time_that_is_none_stops_the_script_before_it_changes_anything(hub):
    done = hub.run("bootstrap.sh", "--name", "pos-hub1", "--reboot-at", "4.30")
    assert done.returncode != 0 and "--reboot-at" in done.stderr
    assert hub.asked() == []
