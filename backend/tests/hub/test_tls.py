"""`hubctl tls` (docs/tls.md): the names and addresses the hub's certificate is good for, written into the hub's
file where the API reads them; an update that writes them again; and the rule on plain http, which goes to the
API's own program as the screens' rule does."""

from __future__ import annotations

from .test_screens import screenctl_calls


def an_address(hub, said: str = "172.19.1.179 172.17.0.1 fe80::1c2:3ff:fe4:5\n") -> None:
    hub.rule("hostname", has=["-I"], out=said)


def test_the_names_are_the_hub_s_own_and_its_addresses(hub):
    an_address(hub)
    done = hub.hubctl("tls", "names")
    assert done.returncode == 0, done.stderr
    # the hub's name as it announces itself, and its IPv4 addresses (Docker's own bridge among them: harmless)
    assert hub.env()["POS_TLS_NAMES"] == "pos-hub1,pos-hub1.local,172.19.1.179,172.17.0.1"
    assert any(c["argv"][-3:] == ["up", "-d", "api"] for c in hub.calls("docker")), "the API makes it again"
    assert hub.as_compose_reads("api", "POS_TLS_NAMES") == "pos-hub1,pos-hub1.local,172.19.1.179,172.17.0.1"


def test_names_that_did_not_change_restart_nothing(hub):
    an_address(hub)
    assert hub.hubctl("tls", "names").returncode == 0
    hub.forget()
    done = hub.hubctl("tls", "names")
    assert done.returncode == 0 and "Unchanged" in done.stdout
    assert not any("up" in c["argv"] for c in hub.calls("docker"))


def test_the_owner_adds_names_of_their_own_and_nothing_else_gets_in(hub):
    an_address(hub)
    hub.env_file.write_text(hub.env_file.read_text() + "POS_TLS_ALSO=pos.lan,10.27.1.5,$(reboot),a b\n")
    assert hub.hubctl("tls", "names", "--no-restart").returncode == 0
    assert hub.env()["POS_TLS_NAMES"] == "pos-hub1,pos-hub1.local,172.19.1.179,172.17.0.1,pos.lan,10.27.1.5"
    assert not any("up" in c["argv"] for c in hub.calls("docker")), "--no-restart: bootstrap starts it itself"


def test_the_rule_on_plain_http_goes_to_the_api_s_own_program(hub):
    assert hub.hubctl("tls", "rule", "on").returncode == 0
    assert hub.hubctl("tls", "rule", "off").returncode == 0
    assert screenctl_calls(hub) == [["encrypted", "on"], ["encrypted", "off"]]


def test_anything_else_is_usage_and_asks_nothing_of_the_hub(hub):
    for words in (("tls", "rule"), ("tls", "rule", "maybe"), ("tls", "forget"), ("tls", "names", "--now")):
        done = hub.hubctl(*words)
        assert done.returncode == 2 and "usage: hubctl tls" in done.stderr, words
    assert hub.asked("docker") == []


def test_the_status_says_what_the_hub_serves(hub):
    an_address(hub)
    told = (
        '{"ca": "-----BEGIN CERTIFICATE-----", "fingerprint": "AB:CD:EF", "port": 8443,'
        ' "names": ["127.0.0.1", "pos-hub1"], "expires": 1830000000}'
    )
    hub.rule("curl", like="/screens/tls", out=told)
    done = hub.hubctl("tls")
    assert done.returncode == 0, done.stderr
    assert "on port 8443" in done.stdout and "AB:CD:EF" in done.stdout and "127.0.0.1, pos-hub1" in done.stdout
    assert "hubctl tls names" in done.stdout, "the names written are not the hub's as it stands"


def test_the_status_of_a_hub_that_serves_no_https(hub):
    hub.rule("curl", like="/screens/tls", code=22)
    done = hub.hubctl("tls", "status")
    assert done.returncode == 0, done.stderr
    assert "https: not served" in done.stdout


def test_an_update_writes_the_names_as_the_hub_stands(hub):
    an_address(hub, "10.27.1.9\n")
    done = hub.hubctl("update", "--no-backup")
    assert done.returncode == 0, done.stderr
    assert hub.env()["POS_TLS_NAMES"] == "pos-hub1,pos-hub1.local,10.27.1.9"
