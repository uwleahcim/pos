"""The hub says on its network that it is one (docs/finding-hubs.md): a service file for avahi, written when a
hub is set up (bootstrap.sh) and at every update (hubctl), so a screen being set up finds the hub by itself."""

from __future__ import annotations

import subprocess
import xml.etree.ElementTree as ET

from .rig import HUB
from .test_update import an_update_waits

SERVICE = "etc/avahi/services/pos-hub.service"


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


def avahi_is_there(hub) -> None:
    (hub.root / "etc/avahi").mkdir(parents=True)


def said(hub) -> dict:
    """What the file tells avahi to say: the service's name, its type, its port and its words."""
    group = ET.parse(hub.root / SERVICE).getroot()
    name = group.find("name")
    service = group.find("service")
    return {
        "name": name.text,
        "wildcards": name.get("replace-wildcards"),
        "type": service.findtext("type"),
        "port": service.findtext("port"),
        "txt": sorted(record.text for record in service.findall("txt-record")),
    }


def test_a_new_hub_says_on_its_network_that_it_is_a_pos_hub(hub):
    avahi_is_there(hub)
    done = ask(hub, "announced pos-hub1")
    assert done.returncode == 0, done.stderr
    assert said(hub) == {
        "name": "%h",  # the machine's own name, as avahi has it
        "wildcards": "yes",
        "type": "_pos-hub._tcp",  # what the app looks for (lib/hub_finder.dart)
        "port": "8000",
        "txt": ["node=pos-hub1", "v=1"],
    }
    # avahi runs as a user of its own: it has to be able to read the file
    assert (hub.root / SERVICE).stat().st_mode & 0o777 == 0o644


def test_a_hub_without_avahi_is_told_and_nothing_stops(hub):
    done = ask(hub, "announced pos-hub1")
    assert done.returncode == 0
    assert "avahi" in done.stdout + done.stderr
    assert not (hub.root / SERVICE).exists()


def test_an_update_makes_a_hub_in_use_say_it_too(hub):
    """Mike's hub was set up before the app could look for one: the update that brings this puts the file
    there, with the name the hub goes by (POS_NODE)."""
    avahi_is_there(hub)
    an_update_waits(hub)
    done = hub.hubctl("update")
    assert done.returncode == 0, done.stderr + done.stdout
    assert said(hub)["txt"] == ["node=hub1", "v=1"] and said(hub)["type"] == "_pos-hub._tcp"


def test_an_update_goes_through_on_a_hub_without_avahi(hub):
    an_update_waits(hub)
    done = hub.hubctl("update")
    assert done.returncode == 0, done.stderr + done.stdout
    assert not (hub.root / SERVICE).exists()
    assert "avahi" in done.stdout + done.stderr


def test_a_name_that_is_no_machines_name_is_not_written_into_the_file(hub):
    """The file is XML that root writes: a name out of /opt/pos/.env goes into it only as a machine's name
    is spelled. The hub is still found, under the machine's own name."""
    avahi_is_there(hub)
    hub.env_file.write_text("POSTGRES_PASSWORD=0123abcd\nPOS_NODE='a<b>&c'\n")
    an_update_waits(hub)
    done = hub.hubctl("update")
    assert done.returncode == 0, done.stderr + done.stdout
    assert said(hub)["txt"] == ["v=1"]


def test_status_says_whether_the_screens_find_the_hub(hub):
    assert "do NOT find this hub" in hub.hubctl("status").stdout
    avahi_is_there(hub)
    an_update_waits(hub)
    assert hub.hubctl("update").returncode == 0
    assert "find this hub by themselves" in hub.hubctl("status").stdout
    # the file is there and avahi is not running: nothing is said on the network
    hub.rule("systemctl", has=["is-active", "avahi-daemon"], code=3)
    assert "do NOT find this hub" in hub.hubctl("status").stdout
