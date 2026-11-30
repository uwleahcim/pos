"""Where the hub may be sent to look for a printer (docs/security.md, "Where the hub can be sent").

`POST /print/identify` connects to an address and reports what answered; `POST /print/discover` tries every
address of the subnets it is given. Both went wherever they were told: this machine, the database beside the
API, a cloud's metadata address, any server on the internet. A printer is on the restaurant's own network, at
an address of that network, on a printer's port: nothing else is tried, and nothing is sent to it."""

from __future__ import annotations

from ipaddress import IPv4Network

import pytest
from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.printing import discover as lan
from pos.printing.discover import Identity, NotAPrinter, lan_subnets, lan_target
from pos.sync.oplog import OpStore

from ..conftest import office

DOCKER = [IPv4Network("172.18.0.0/16")]
"""The network Docker gave the hub's own services, as the API's container sees it."""

ELSEWHERE = [
    "127.0.0.1",  # this machine
    "127.0.0.1:8000",  # the API itself
    "127.8.9.10",
    "0.0.0.0",
    "localhost",
    "db",  # the database beside the API
    "db:5432",
    "door:8090",
    "host.docker.internal",
    "printer.local",  # a name is looked up by whoever answers for it
    "169.254.169.254",  # a cloud's metadata
    "169.254.169.254:80",
    "169.254.7.7",
    "8.8.8.8",  # the internet
    "172.32.0.1",
    "192.169.1.1",
    "100.64.0.1",
    "224.0.0.251",
    "255.255.255.255",
    "::1",
    "[::1]:9100",
    "fd00::5",
    "::ffff:10.0.0.5",
    "010.0.0.5",
    "10.0.0.5/24",
    "http://10.0.0.5",
    "10.0.0.5:9100/x",
    "10.0.0.5 ",
    "",
]
"""Not a printer's address on the restaurant's network."""

NO_PRINTER_PORT = ["10.0.0.5:22", "10.0.0.5:80", "10.0.0.5:5432", "10.0.0.5:8000", "10.0.0.5:9099", "10.0.0.5:9110"]
NOT_A_PORT = ["10.0.0.5:", "10.0.0.5:abc", "10.0.0.5:99999", "10.0.0.5:-1", "10.0.0.5:9100:9100", "10.0.0.5:9１00"]


# --- what an address may be --------------------------------------------------------------------------------


@pytest.mark.parametrize(
    ("address", "target"),
    [
        ("10.27.1.50", ("10.27.1.50", 9100)),
        ("192.168.1.20:9100", ("192.168.1.20", 9100)),
        ("172.19.1.14", ("172.19.1.14", 9100)),  # a restaurant's network may be in the range Docker likes
        ("172.16.0.9:9101", ("172.16.0.9", 9101)),  # the second port of a print server
        ("172.31.255.254:9109", ("172.31.255.254", 9109)),
    ],
)
def test_an_address_of_the_restaurants_network_on_a_printers_port(address, target):
    assert lan_target(address, own=DOCKER) == target


@pytest.mark.parametrize("address", ELSEWHERE + NO_PRINTER_PORT + NOT_A_PORT)
def test_anything_else_is_no_printers_address(address):
    with pytest.raises(NotAPrinter):
        lan_target(address, own=DOCKER)


def test_the_hubs_own_services_are_not_the_restaurants_network():
    for address in ("172.18.0.1", "172.18.0.2", "172.18.0.3:9100", "172.18.255.254"):
        with pytest.raises(NotAPrinter):
            lan_target(address, own=DOCKER)
    assert lan_target("172.18.0.2") == ("172.18.0.2", 9100)  # a hub that runs in no container has no such network
    assert lan_target("172.19.0.2", own=DOCKER) == ("172.19.0.2", 9100)


def test_the_subnets_to_search_are_the_restaurants_and_a_hint_that_is_not_is_dropped():
    asked = ["10.27.1.0/24", "127.0.0.0/24", "8.8.8.0/24", "169.254.169.0/24", "172.18.0.0/24", "192.168.1.77/24", "x"]
    assert lan_subnets(asked, own=DOCKER) == ["10.27.1.0/24", "192.168.1.0/24"]
    assert lan_subnets(["10.0.0.0/8"], own=DOCKER) == ["10.0.0.0/24"]  # never more than 254 addresses of one
    assert lan_subnets(["172.16.0.0/12"], own=DOCKER) == ["172.16.0.0/24"]
    assert lan_subnets(["0.0.0.0/0", "10.0.0.0/7", "172.0.0.0/8"], own=DOCKER) == []  # not all of it is the LAN's
    with pytest.raises(NotAPrinter):
        lan_subnets(["10.27.1.0/24", "8.8.8.0/24"], own=DOCKER, strict=True)


# --- through the API ---------------------------------------------------------------------------------------


class Asked:
    """What the hub was sent to look at, in place of the looking itself."""

    def __init__(self, monkeypatch, own=()) -> None:
        self.identified: list[str] = []
        self.searched: list[tuple[list[str], int]] = []
        monkeypatch.setattr(lan, "identify", self._identify)
        monkeypatch.setattr(lan, "discover", self._discover)
        monkeypatch.setattr(lan, "container_networks", lambda: list(own))
        monkeypatch.setattr(lan, "own_addresses", lambda: ["172.18.0.3"] if own else ["192.168.50.7"])

    async def _identify(self, address: str, **_) -> Identity:
        self.identified.append(address)
        return Identity(address, reachable=True, dialect="escpos", kind="receipt")

    async def _discover(self, subnets: list[str], *, port: int = 9100, **_) -> list[Identity]:
        self.searched.append((list(subnets), port))
        return []


def hub() -> tuple[TestClient, dict[str, str]]:
    c = TestClient(create_app(OpStore()))
    return c, office(c)


@pytest.mark.parametrize("address", ELSEWHERE + NO_PRINTER_PORT + NOT_A_PORT + ["172.18.0.2"])
def test_identify_goes_nowhere_but_a_printers_address(address, monkeypatch):
    asked = Asked(monkeypatch, own=DOCKER)
    c, mike = hub()
    answer = c.post("/print/identify", json={"address": address}, headers=mike)
    assert answer.status_code == 422, answer.text
    assert answer.json()["detail"]["error"] == "not_a_printer"
    assert "192.168." in answer.json()["detail"]["message"]  # it says what an address looks like
    assert asked.identified == []  # nothing was connected to


def test_identify_asks_a_printer_on_the_restaurants_network(monkeypatch):
    asked = Asked(monkeypatch, own=DOCKER)
    c, mike = hub()
    for address in ("10.27.1.50", "172.19.1.14:9100", "192.168.1.20:9101"):
        answer = c.post("/print/identify", json={"address": address}, headers=mike)
        assert (answer.status_code, answer.json()["dialect"]) == (200, "escpos"), answer.text
    assert asked.identified == ["10.27.1.50", "172.19.1.14:9100", "192.168.1.20:9101"]  # as it was typed
    # and still only for a manager
    assert c.post("/print/identify", json={"address": "10.27.1.50"}).status_code == 401
    assert len(asked.identified) == 3


def test_a_search_covers_the_restaurants_subnets_and_nothing_else(monkeypatch):
    asked = Asked(monkeypatch, own=DOCKER)
    c, mike = hub()
    # what a screen has: its own addresses, among them some that are nobody's network
    has = ["10.27.1.33", "127.0.0.1", "169.254.12.9", "8.8.8.8", "172.18.0.9", "fe80::1", "192.168.1.5:8000"]
    answer = c.post("/print/discover", json={"addresses": has}, headers=mike)
    assert answer.status_code == 200, answer.text
    # the hub's own address inside Docker (172.18.0.3) names no subnet either
    assert asked.searched == [(["10.27.1.0/24", "192.168.1.0/24"], 9100)]
    assert answer.json()["subnets"] == ["10.27.1.0/24", "192.168.1.0/24"]


@pytest.mark.parametrize(
    "body",
    [
        {"subnets": ["127.0.0.0/24"]},
        {"subnets": ["10.27.1.0/24", "8.8.8.0/24"]},
        {"subnets": ["169.254.169.0/24"]},
        {"subnets": ["172.18.0.0/24"]},
        {"subnets": ["db/24"]},
        {"subnets": ["10.27.1.0/24"], "port": 22},
        {"addresses": ["10.27.1.33"], "port": 5432},
        {"addresses": ["10.27.1.33"], "port": 8000},
    ],
)
def test_a_search_told_to_look_elsewhere_looks_nowhere(body, monkeypatch):
    asked = Asked(monkeypatch, own=DOCKER)
    c, mike = hub()
    answer = c.post("/print/discover", json=body, headers=mike)
    assert answer.status_code == 422, answer.text
    assert asked.searched == []


def test_a_hub_in_no_container_searches_the_network_it_is_on(monkeypatch):
    asked = Asked(monkeypatch)  # a developer's machine: its own address is the network's
    c, mike = hub()
    assert c.post("/print/discover", json={}, headers=mike).status_code == 200
    assert asked.searched == [(["192.168.50.0/24"], 9100)]


def test_a_search_with_nowhere_to_look_says_so(monkeypatch):
    asked = Asked(monkeypatch, own=DOCKER)
    c, mike = hub()
    answer = c.post("/print/discover", json={"addresses": ["127.0.0.1", "8.8.8.8"]}, headers=mike)
    assert (answer.status_code, answer.json()) == (200, {"subnets": [], "found": []})
    assert asked.searched == []


# --- which networks are the hub's own ----------------------------------------------------------------------


def test_this_machines_networks_are_read_and_loopback_is_not_one():
    nets = lan.own_networks()
    assert all(isinstance(net, IPv4Network) and not net.is_loopback for net in nets)
    assert len(set(nets)) == len(nets)


def test_only_a_hub_in_a_container_has_networks_that_are_not_the_restaurants(monkeypatch):
    monkeypatch.setattr(lan, "own_networks", lambda: list(DOCKER))
    monkeypatch.setattr(lan.os.path, "exists", lambda path: False)
    assert lan.container_networks() == []
    monkeypatch.setattr(lan.os.path, "exists", lambda path: path == "/.dockerenv")
    assert lan.container_networks() == DOCKER
