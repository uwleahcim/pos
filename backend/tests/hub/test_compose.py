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

SERVICES = {"db", "api", "pbx", "door", "tunnel"}


def config(**env: str) -> dict:
    done = subprocess.run(
        [
            REAL_DOCKER,
            "compose",
            "-f",
            str(HUB / "docker-compose.yml"),
            "--profile",
            "pbx",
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
