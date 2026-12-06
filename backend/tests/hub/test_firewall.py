"""`hubctl firewall`: which networks reach the hub's API.

Docker publishes a port past the hub's firewall: ufw's "port 8000 from the POS network only" never applied,
and the API answered every address that could reach the hub. The rule is now put where Docker heeds it (its
DOCKER-USER chain), by the owner, who names the networks the screens are on
(docs/hub-operations.md, "Who reaches the hub")."""

from __future__ import annotations

ACCESS = """\
INFO:     172.19.1.21:51234 - "GET /orders HTTP/1.1" 200 OK
INFO:     172.19.1.22:40000 - "GET /feed HTTP/1.1" 200 OK
INFO:     10.27.1.40:50000 - "POST /orders/12/ops HTTP/1.1" 200 OK
INFO:     127.0.0.1:55555 - "GET /health HTTP/1.1" 200 OK
INFO:     172.21.0.1:44444 - "GET /health HTTP/1.1" 200 OK
INFO:     172.19.1.21:51299 - "GET /menu HTTP/1.1" 200 OK
pos.online: asked GloriaFood, 0 came
"""


BRIDGES = ["docker0", "br-0a1b2c3d4e5f", "br-6a7b8c9d0e1f"]


def a_running_hub(hub, access: str = "", bridges: list[str] | None = None) -> None:
    hub.rule("docker", has=["logs"], like="--since 24h", out=access)
    # the hub's own Docker networks: what comes from them is the hub itself
    hub.rule("docker", has=["network", "ls"], out="aaa\nbbb\n")
    hub.rule("docker", has=["network", "inspect"], like="IPAM", out="172.17.0.0/16 172.21.0.0/16 172.22.0.0/16 \n")
    # and the interface each of them is on the hub (Docker's own bridge, and one for each network of the services)
    names = "".join(f"{name}\n" for name in (BRIDGES if bridges is None else bridges))
    hub.rule("docker", has=["network", "inspect"], like="bridge.name", out=names)


def rules(hub) -> list[str]:
    return [line.removeprefix("iptables -w ") for line in hub.asked("iptables")]


def test_only_the_networks_named_reach_the_api(hub):
    a_running_hub(hub)
    done = hub.hubctl("firewall", "on", "172.19.1.0/24,10.27.1.0/24")
    assert done.returncode == 0, done.stderr
    put = rules(hub)
    chain = [rule for rule in put if rule.startswith("-A POS-API")]
    assert chain == [
        # what the hub's own containers send (the door to the API) is not from outside
        "-A POS-API -i docker0 -j RETURN",
        "-A POS-API -i br-0a1b2c3d4e5f -j RETURN",
        "-A POS-API -i br-6a7b8c9d0e1f -j RETURN",
        # plain http and https alike (docs/tls.md)
        "-A POS-API -p tcp -s 172.19.1.0/24 -m conntrack --ctorigdstport 8000 --ctdir ORIGINAL -j RETURN",
        "-A POS-API -p tcp -s 172.19.1.0/24 -m conntrack --ctorigdstport 8443 --ctdir ORIGINAL -j RETURN",
        "-A POS-API -p tcp -s 10.27.1.0/24 -m conntrack --ctorigdstport 8000 --ctdir ORIGINAL -j RETURN",
        "-A POS-API -p tcp -s 10.27.1.0/24 -m conntrack --ctorigdstport 8443 --ctdir ORIGINAL -j RETURN",
        "-A POS-API -p tcp -m conntrack --ctorigdstport 8000 --ctdir ORIGINAL -j DROP",
        "-A POS-API -p tcp -m conntrack --ctorigdstport 8443 --ctdir ORIGINAL -j DROP",
    ]
    assert "-F POS-API" in put and put.index("-F POS-API") < put.index(chain[0])
    assert hub.env()["POS_API_FROM"] == "172.19.1.0/24,10.27.1.0/24"
    assert "hubctl firewall off" in done.stdout


def test_only_dockers_own_interfaces_count_as_the_hub_itself(hub):
    """Before, whatever came in on an interface named `br-…` was let on as the hub's own containers. A hub
    whose own network is a bridge of that name (`br-lan`) let everybody on it through, whatever was named.
    Docker says which interfaces are its networks', and only those are."""
    a_running_hub(hub)
    assert hub.hubctl("firewall", "on", "172.19.1.0/24").returncode == 0
    let_on = [rule for rule in rules(hub) if rule.startswith("-A POS-API -i ")]
    assert let_on == [f"-A POS-API -i {name} -j RETURN" for name in BRIDGES]
    assert not any("+" in rule for rule in rules(hub))
    (asked,) = hub.asked("docker", "network", "ls", "driver=bridge")  # the networks that are bridges on the hub
    assert "-q" in asked.split()


def test_a_name_that_is_no_interface_stops_the_rule_and_nothing_is_saved(hub):
    for odd in (["docker0", "br-+"], ["docker0", "-j ACCEPT"], ["a-name-too-long-for-one"], []):
        a_running_hub(hub, bridges=odd)
        done = hub.hubctl("firewall", "on", "172.19.1.0/24")
        assert done.returncode != 0 and "Docker" in done.stderr, odd
        assert not any(rule.startswith(("-A", "-F", "-I")) for rule in rules(hub)), odd
        assert "POS_API_FROM" not in hub.env()


def test_a_docker_that_does_not_say_its_networks_stops_the_rule_too(hub):
    a_running_hub(hub)
    hub.rule("docker", has=["network", "ls"], like="driver=bridge", code=1, err="Cannot connect to the Docker daemon\n")
    done = hub.hubctl("firewall", "on", "172.19.1.0/24")
    assert done.returncode != 0 and "POS_API_FROM" not in hub.env()
    assert not any(rule.startswith(("-A", "-F", "-I")) for rule in rules(hub))


def test_a_line_of_the_log_that_only_looks_like_an_address_does_not_hide_the_others(hub):
    """`999.300.1.1` stopped the reading of the whole log, quietly: the hub then knew of no address that
    had reached it, and shut a screen out without a word."""
    odd = 'INFO:     999.300.1.1:5 - "GET / HTTP/1.1" 404 Not Found\n'
    a_running_hub(hub, odd + ACCESS + odd)
    done = hub.hubctl("firewall", "on", "172.19.1.0/24")
    assert done.returncode != 0 and "10.27.1.40" in done.stderr and "999" not in done.stderr
    assert "POS_API_FROM" not in hub.env()
    said = hub.hubctl("firewall", "status").stdout
    assert "10.27.1.40" in said and "172.19.1.21" in said


def test_status_says_when_a_network_of_the_hubs_is_newer_than_the_rule(hub):
    """The services' networks made anew (a `docker compose down`, a compose file with another network) are on
    interfaces the rule has not heard of: the door would be turned away from the API like a stranger."""
    a_running_hub(hub)
    hub.hubctl("firewall", "on", "172.19.1.0/24")
    assert "hubctl firewall apply" not in hub.hubctl("firewall", "status").stdout
    hub.rule("iptables", has=["-C", "POS-API", "-i", "br-6a7b8c9d0e1f"], code=1)
    said = hub.hubctl("firewall", "status").stdout
    assert "only 172.19.1.0/24" in said and "hubctl firewall apply" in said


def test_the_rule_is_where_docker_heeds_it_once(hub):
    a_running_hub(hub)
    hub.rule("iptables", has=["-C", "DOCKER-USER"], code=1)  # not there yet
    assert hub.hubctl("firewall", "on", "172.19.1.0/24").returncode == 0
    assert "-I DOCKER-USER 1 -j POS-API" in rules(hub)
    hub.forget()
    hub.rule("iptables", has=["-C", "DOCKER-USER"], code=0)  # there already
    assert hub.hubctl("firewall", "on", "172.19.1.0/24").returncode == 0
    assert not any(rule.startswith("-I DOCKER-USER") for rule in rules(hub))


def test_it_is_put_back_whenever_docker_starts(hub):
    a_running_hub(hub)
    assert hub.hubctl("firewall", "on", "172.19.1.0/24").returncode == 0
    unit = (hub.root / "etc/systemd/system/pos-firewall.service").read_text()
    assert "ExecStart=/usr/local/bin/hubctl firewall apply" in unit
    assert "After=docker.service" in unit and "PartOf=docker.service" in unit and "WantedBy=docker.service" in unit
    assert hub.asked("systemctl") == ["systemctl daemon-reload", "systemctl enable pos-firewall.service"]
    hub.forget()
    assert hub.hubctl("firewall", "apply").returncode == 0  # what the unit runs: the saved networks again
    assert any(rule.startswith("-A POS-API -p tcp -s 172.19.1.0/24 ") for rule in rules(hub))


def test_a_screen_that_reached_the_hub_today_is_not_shut_out_by_a_slip(hub):
    """The owner names the networks. A screen on a network that was left out would lose the POS in the
    middle of service: the hub says which addresses it has seen, and changes nothing."""
    a_running_hub(hub, ACCESS)
    done = hub.hubctl("firewall", "on", "172.19.1.0/24")
    assert done.returncode != 0
    assert "10.27.1.40" in done.stderr and "172.19.1.21" not in done.stderr
    assert "127.0.0.1" not in done.stderr and "172.21.0.1" not in done.stderr  # the hub itself is nobody's screen
    assert rules(hub) == [] and "POS_API_FROM" not in hub.env()
    assert hub.hubctl("firewall", "on", "172.19.1.0/24", "--yes").returncode == 0  # it was no screen
    assert hub.env()["POS_API_FROM"] == "172.19.1.0/24"


def test_status_says_who_may_and_who_did(hub):
    a_running_hub(hub, ACCESS)
    said = hub.hubctl("firewall", "status").stdout
    assert "every address that can reach the hub" in said
    assert "10.27.1.40" in said and "172.19.1.21" in said and "172.19.1.22" in said
    assert "172.21.0.1" not in said and "127.0.0.1" not in said
    hub.hubctl("firewall", "on", "172.19.1.0/24,10.27.1.0/24")
    said = hub.hubctl("firewall", "status").stdout
    assert "only 172.19.1.0/24,10.27.1.0/24" in said


def test_off_is_as_before(hub):
    a_running_hub(hub)
    hub.hubctl("firewall", "on", "172.19.1.0/24")
    hub.forget()
    done = hub.hubctl("firewall", "off")
    assert done.returncode == 0, done.stderr
    assert rules(hub) == ["-D DOCKER-USER -j POS-API", "-F POS-API", "-X POS-API"]
    assert "POS_API_FROM" not in hub.env()
    assert not (hub.root / "etc/systemd/system/pos-firewall.service").exists()
    assert "systemctl disable pos-firewall.service" in hub.asked("systemctl")


def test_what_is_no_network_is_turned_away_and_nothing_changes(hub):
    a_running_hub(hub)
    for bad in ("172.19.1.0/33", "the-lan", "172.19.1.0/24;id", "0.0.0.0/0", "", "172.19.1.0/24,,"):
        done = hub.hubctl("firewall", "on", bad)
        assert done.returncode == 2, bad
        assert rules(hub) == [] and "POS_API_FROM" not in hub.env()


def test_an_address_with_its_network_is_taken_as_the_network(hub):
    a_running_hub(hub)
    assert hub.hubctl("firewall", "on", "172.19.1.179/24, 10.27.1.5").returncode == 0
    assert hub.env()["POS_API_FROM"] == "172.19.1.0/24,10.27.1.5/32"


def test_a_docker_without_the_chain_is_said_and_nothing_is_saved(hub):
    a_running_hub(hub)
    hub.rule("iptables", has=["-n", "-L", "DOCKER-USER"], code=1, err="iptables: No chain/target/match by that name.\n")
    done = hub.hubctl("firewall", "on", "172.19.1.0/24")
    assert done.returncode != 0 and "DOCKER-USER" in done.stderr
    assert "POS_API_FROM" not in hub.env()
    assert not (hub.root / "etc/systemd/system/pos-firewall.service").exists()


def test_a_hub_that_was_never_told_has_nothing_to_apply(hub):
    assert hub.hubctl("firewall", "apply").returncode == 0
    assert rules(hub) == []
