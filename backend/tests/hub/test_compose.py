"""The hub's services as infra/hub/docker-compose.yml sets them up, read back from Docker Compose itself
(`docker compose config`, which needs no Docker running): who shares a network with whom, what each may do,
how big its log grows, and which images it runs (docs/hub-operations.md, "The hub's containers")."""

from __future__ import annotations

import ipaddress
import json
import os
import re
import subprocess

import pytest

from .rig import HUB, REAL_DOCKER, REPO

pytestmark = pytest.mark.skipif(REAL_DOCKER is None, reason="Docker Compose reads the file, and is not here")

SERVICES = {"db", "api", "pbx", "door", "tunnel", "oldpos", "oldpos-folder"}


def config(**env: str) -> dict:
    done = subprocess.run(
        [
            REAL_DOCKER,
            "compose",
            "-f",
            str(HUB / "docker-compose.yml"),
            "--profile",
            "pbx",
            "--profile",
            "oldpos",
            "--profile",
            "oldpos-folder",
            "config",
            "--format",
            "json",
        ],
        capture_output=True,
        text=True,
        check=True,
        cwd=HUB,
        env={"PATH": os.environ["PATH"], "HOME": "/nonexistent", "POSTGRES_PASSWORD": "x", **env},
    )
    return json.loads(done.stdout)


@pytest.fixture(scope="module")
def services() -> dict:
    found = config()["services"]
    assert set(found) == SERVICES
    return found


def networks(service: dict) -> set[str]:
    return set(service.get("networks") or {})


def test_what_can_be_reached_from_outside_shares_no_network_with_the_database_or_the_pbx(services):
    """The door is the one thing on the hub that the internet reaches (through the tunnel). Before, it sat on
    the same network as the database and the PBX's manager port, and could have opened both."""
    reachable = networks(services["door"]) | networks(services["tunnel"])
    assert not reachable & networks(services["db"])
    assert not reachable & networks(services["pbx"])
    assert networks(services["db"]) == networks(services["pbx"]) == {"internal"}
    assert networks(services["tunnel"]) == {"door"}  # the door and nothing else of the hub
    assert networks(services["door"]) == {"door", "door-api"}
    assert networks(services["api"]) == {"internal", "door-api"}  # the door reaches the API, and only the API


def test_no_service_is_left_on_a_network_nobody_chose(services):
    assert all("default" not in networks(service) for service in services.values())


@pytest.mark.parametrize("name", sorted(SERVICES))
def test_a_services_log_is_kept_small(services, name):
    """Before, each service's log grew for as long as the hub ran, on the disk the database is on."""
    logging = services[name]["logging"]
    assert logging["driver"] == "json-file"
    assert logging["options"] == {"max-size": "20m", "max-file": "5"}


@pytest.mark.parametrize("name", sorted(SERVICES))
def test_a_service_can_do_no_more_than_it_was_started_with(services, name):
    service = services[name]
    assert service["security_opt"] == ["no-new-privileges:true"]
    assert service["cap_drop"] == ["ALL"] and not service.get("cap_add")
    assert service["read_only"] is True
    assert not service.get("privileged")
    # what it may write besides its own volumes is gone when it stops
    assert "/tmp" in [entry.split(":")[0] for entry in service.get("tmpfs", [])]


@pytest.mark.parametrize("name", sorted(SERVICES))
def test_a_service_has_a_most_it_may_take_of_the_hub(services, name):
    service = services[name]
    assert int(service["mem_limit"]) >= 64 * 1024 * 1024
    assert 16 <= int(service["pids_limit"]) <= 4096


def test_the_most_the_api_and_the_database_may_take_can_be_set_on_a_hub():
    found = config(POS_API_MEMORY="4g", POS_DB_MEMORY="3g")["services"]
    assert int(found["api"]["mem_limit"]) == 4 * 1024**3 and int(found["db"]["mem_limit"]) == 3 * 1024**3


def test_the_database_runs_as_its_own_user_not_as_root(services):
    """With every capability dropped, the image's start as root (which hands the files to `postgres` and
    then becomes it) cannot work; the files are that user's already, on a new hub and an old one."""
    assert services["db"]["user"] == "postgres"
    assert "/run/postgresql" in [entry.split(":")[0] for entry in services["db"]["tmpfs"]]


def test_the_pbx_tunnel_reads_its_key_and_takes_no_host_key_it_does_not_know(services):
    """Before, the folder with the hub's private key for the PBX was the tunnel's to write, and the tunnel
    took whatever host key the machine at the PBX's address showed when it had none on file."""
    (mount,) = services["pbx"]["volumes"]
    assert mount["target"] == "/pbx" and mount.get("read_only") is True
    command = " ".join(services["pbx"]["command"])
    assert "StrictHostKeyChecking=yes" in command and "accept-new" not in command
    assert "UserKnownHostsFile=/pbx/known_hosts" in command


def test_every_port_the_hub_opens_says_on_which_address(services):
    """`8000:8000` with no address is opened on IPv6 as well (`[::]:8000`), and the rules of `hubctl firewall`
    that say which networks reach the API are IPv4 rules: on IPv6 the port was nobody's to close. With
    `0.0.0.0` nothing listens there at all."""
    opened = [(name, port) for name, service in services.items() for port in service.get("ports", [])]
    assert len(opened) == 4
    for name, port in opened:
        said = port.get("host_ip")
        assert said, f"{name} opens {port['published']} on every address, IPv6 too"
        assert ipaddress.ip_address(said).version == 4, f"{name} opens {port['published']} on {said}"


def test_only_the_api_and_the_door_can_be_reached_from_the_hub_itself(services):
    def published(name: str) -> list[tuple[str, int]]:
        return [(port["host_ip"], int(port["published"])) for port in services[name].get("ports", [])]

    # the screens, in plain http and over https; the firewall says which networks (pos-firewall)
    assert published("api") == [("0.0.0.0", 8000), ("0.0.0.0", 8443)]
    assert published("door") == [("127.0.0.1", 8090)]
    assert published("db") == [("127.0.0.1", 5432)]
    assert published("pbx") == [] and published("tunnel") == []
    assert published("oldpos") == [] and published("oldpos-folder") == []


def test_the_old_pos_s_cable_is_on_no_network_and_has_its_port_and_its_folder_only(services):
    """It listens on a serial port and writes a mirror: nothing it does needs the database, the API or the
    world, so it is given none of them."""
    cable = services["oldpos"]
    assert cable["network_mode"] == "none" and not networks(cable)
    assert [device["target"] for device in cable["devices"]] == ["/dev/oldpos"]
    assert [(mount["source"], mount["target"]) for mount in cable["volumes"]] == [("pos-oldpos", "/oldpos")]
    assert cable["command"][:4] == ["python", "-m", "pos.oldpos.cable", "/dev/oldpos"]
    assert ("pos-oldpos", "/oldpos") in [(mount["source"], mount["target"]) for mount in services["api"]["volumes"]]


def test_the_old_pos_s_folder_is_read_only_and_its_reader_on_no_network(services):
    """On the same computer as the old POS's stations: their folder is mounted read-only, and the reader has
    nothing else of the old POS, no network and a small share of the box."""
    reader = services["oldpos-folder"]
    assert reader["network_mode"] == "none" and not networks(reader)
    mounts = {mount["target"]: mount for mount in reader["volumes"]}
    assert set(mounts) == {"/source", "/oldpos"}
    assert mounts["/source"]["read_only"] is True and mounts["/oldpos"]["source"] == "pos-oldpos"
    assert reader["command"][:4] == ["python", "-m", "pos.oldpos.folder", "/source"]
    assert float(reader["cpus"]) <= 0.5


PINNED = r"[a-z0-9./-]+:[0-9][A-Za-z0-9._-]*@sha256:[0-9a-f]{64}"


def test_the_database_image_is_one_version_by_its_digest(services):
    """`postgres:16-alpine` is whatever that name points at on the day a hub pulls it."""
    assert re.fullmatch(r"postgres:16\.\d+-alpine[0-9.]*@sha256:[0-9a-f]{64}", services["db"]["image"])


def test_the_images_the_backend_is_built_from_are_versions_by_their_digests():
    dockerfile = (REPO / "backend" / "Dockerfile").read_text()
    bases = re.findall(r"^FROM (\S+)", dockerfile, re.M)
    assert len(bases) >= 4
    for base in bases:
        assert base == "${CLOUDFLARED_IMAGE}" or re.fullmatch(PINNED, base), base
    assert {base.split(":")[0] for base in bases if base.startswith("python")} == {"python"}
    assert len({base for base in bases if base.startswith("python")}) == 1  # one Python for every stage
    (tunnel,) = re.findall(r"^ARG CLOUDFLARED_IMAGE=(\S+)", dockerfile, re.M)
    assert re.fullmatch(r"cloudflare/cloudflared:\d{4}\.\d+\.\d+@sha256:[0-9a-f]{64}", tunnel)


def test_the_example_file_names_the_tunnel_program_at_the_version_the_image_is_built_with():
    # The example shows whoever keeps a hub how to write another version in /opt/pos/.env. One that is older
    # than the pin would put a hub back on the version the pin was moved away from.
    dockerfile = (REPO / "backend" / "Dockerfile").read_text()
    (pinned,) = re.findall(r"^ARG CLOUDFLARED_IMAGE=cloudflare/cloudflared:([0-9.]+)@", dockerfile, re.M)
    example = (REPO / "infra" / "hub" / "env.example").read_text()
    (shown,) = re.findall(r"^#POS_TUNNEL_IMAGE=cloudflare/cloudflared:([0-9.]+)$", example, re.M)
    assert shown == pinned


# What the guides tell whoever keeps a hub to write in /opt/pos/.env (docs/hub-reliability.md, "One pool of
# connections"; docs/delivery.md, "The most each is asked in a day" and "A list of addresses while typing").
# Docker Compose hands a container only the names its service lists, so one that is missing here is a
# setting that changes nothing on a hub, whatever the file says.
SET_ON_A_HUB = {
    "POS_DB_POOL",
    "POS_MAPS_SUGGEST_MONTHLY",
    "POS_MAPS_MAPBOX_KEY",
    "POS_MAPS_MAPBOX_MONTHLY",
    "POS_MAPS_MAPBOX_ROUTES_DAILY",
    "POS_MAPS_MAPBOX_TRAFFIC_DAILY",
    "POS_MAPS_AZURE_KEY",
    "POS_MAPS_AZURE_MONTHLY",
    "POS_MAPS_AZURE_ROUTES_DAILY",
    "POS_MAPS_AZURE_TRAFFIC_DAILY",
}
# The names the backend puts together and spells out nowhere (pos.maps.lookups_from_env).
PUT_TOGETHER = {f"POS_MAPS_{name}_{what}_DAILY" for name in ("MAPBOX", "AZURE") for what in ("ROUTES", "TRAFFIC")}


def test_a_setting_the_guides_promise_reaches_the_api(services):
    missing = SET_ON_A_HUB - set(services["api"]["environment"])
    assert not missing, f"written in /opt/pos/.env and never handed to the api: {sorted(missing)}"


def test_what_the_hubs_file_says_is_what_the_api_is_handed():
    said = {name: str(number) for number, name in enumerate(sorted(SET_ON_A_HUB), start=7)}
    handed = config(**said)["services"]["api"]["environment"]
    assert {name: handed[name] for name in said} == said
    unset = config()["services"]["api"]["environment"]
    assert {unset[name] for name in said} == {""}  # a file that says nothing: each reader takes "" for "unless set"


def test_the_api_is_handed_no_setting_the_backend_never_reads(services):
    source = "".join(path.read_text() for path in sorted((REPO / "backend" / "src" / "pos").rglob("*.py")))
    read = set(re.findall(r"\bPOS_[A-Z0-9_]+", source)) | PUT_TOGETHER
    unread = {name for name in services["api"]["environment"] if name.startswith("POS_")} - read
    assert not unread, f"handed to the api and read nowhere in the backend: {sorted(unread)}"


def test_the_example_file_shows_no_setting_that_nothing_takes():
    shown = set(re.findall(r"\b(?:POS|COMPOSE)_[A-Z0-9_]+", (HUB / "env.example").read_text()))
    takes = "".join((HUB / name).read_text() for name in ("docker-compose.yml", "hubctl", "bootstrap.sh"))
    nobody = sorted(name for name in shown if not re.search(rf"\b{name}\b", takes))
    assert not nobody, f"in env.example, and neither the compose file nor hubctl nor bootstrap.sh takes it: {nobody}"
