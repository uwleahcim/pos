"""What is typed at the hub's terminal is taken as a name, a secret, an address: never as part of a command,
a statement to the database or a piece of JSON (docs/hub-operations.md, "What hubctl takes from you")."""

from __future__ import annotations

import json

import pytest

from .rig import mode


@pytest.mark.parametrize(
    "target",
    [
        "-oProxyCommand=touch /tmp/owned",
        "root@pbx.example.org;id",
        "root@pbx.example.org -oProxyCommand=id",
        "root@-oProxyCommand=id",
        "root@$(id)",
        "root@pbx.example.org\nPOS_SECRET=mine",
        "pbx.example.org",
        "",
    ],
)
def test_the_pbx_is_named_user_at_host_and_nothing_else(hub, target):
    """Before, whatever was typed went to ssh as it was (an option of ssh's, with a command of the typist's)
    and into the hub's file of secrets (a line of its own, with a setting of the typist's)."""
    hub.a_pbx()
    before = hub.env_file.read_text()
    done = hub.hubctl("pbx", "link", target, input="secret\n")
    assert done.returncode == 2 and "user@host" in done.stderr
    assert hub.asked("ssh") == [] and hub.asked("ssh-keygen") == [] and hub.asked("docker") == []
    assert hub.env_file.read_text() == before


@pytest.mark.parametrize("user", ["pos$(id)", "pos\nPOS_SECRET=mine", "a b", "-x", ""])
def test_the_ami_user_is_a_plain_name(hub, user):
    hub.a_pbx()
    before = hub.env_file.read_text()
    done = hub.hubctl("pbx", "link", "root@pbx.example.org", user, input="secret\n")
    if user == "":  # no name given is the usual one, as before
        assert done.returncode == 0 and hub.env()["POS_AMI_USER"] == "pos"
        return
    assert done.returncode == 2 and "AMI user" in done.stderr
    assert hub.asked("ssh") == [] and hub.env_file.read_text() == before


def test_a_test_push_goes_out_as_json_whatever_the_screen_is_called(hub):
    """Before, the name was pasted between quotes by hand: a screen called `Mike's "bar" iPad` sent broken
    JSON, and one called `x","kind":"voip` sent what its name said."""
    hub.rule("curl", like="/push/test", stdin=True, out='{"configured": false}')
    name = 'Mike\'s "bar" iPad \\ no. 2 $HOME'
    done = hub.hubctl("push", "test", name, "voip")
    assert done.returncode == 0, done.stderr
    (call,) = hub.calls("curl")
    assert json.loads(call["stdin"]) == {"device": name, "kind": "voip"}
    assert "-X" in call["argv"] and "http://127.0.0.1:8000/push/test" in call["argv"]
    hub.forget()
    hub.hubctl("push", "test", 'x","kind":"voip')
    assert json.loads(hub.calls("curl")[0]["stdin"]) == {"device": 'x","kind":"voip', "kind": "alert"}


def test_a_test_push_is_an_alert_or_a_call(hub):
    done = hub.hubctl("push", "test", "ipad1", "everything")
    assert done.returncode == 2 and hub.asked("curl") == []


def test_a_key_taken_off_the_app_is_named_to_the_database_never_pasted_into_its_statement(hub):
    hub.rule("docker", has=["exec", "psql"], stdin=True)
    assert hub.hubctl("maps", "forget").returncode == 0
    (call,) = hub.calls("docker", "psql")
    argv = call["argv"]
    assert "name=maps" in argv and "-c" not in argv
    assert call["stdin"].strip() == "DELETE FROM hub_key WHERE name = :'name'"


def test_apples_bundle_id_is_a_bundle_id(hub, tmp_path):
    key = tmp_path / "AuthKey_ABC123DEFG.p8"
    key.write_text("-----BEGIN PRIVATE KEY-----\nMIG\n-----END PRIVATE KEY-----\n")
    before = hub.env_file.read_text()
    done = hub.hubctl("push", "apple", str(key), "ABC123DEFG", "N46M58VZD4", "org.x\nPOS_SECRET=mine")
    assert done.returncode == 2 and "bundle id" in done.stderr
    assert hub.env_file.read_text() == before and not (hub.home / "apns").exists()


def test_forgetting_the_push_key_leaves_its_folder_the_apis_own(hub):
    """`push forget` removed /opt/pos/apns and started the API, which mounts it: Docker makes a folder nobody
    made, as root's and open to every user of the hub to look into, and the next key was put in there."""
    apns = hub.home / "apns"
    apns.mkdir(mode=0o700)
    (apns / "AuthKey_ABC123DEFG.p8").write_text("-----BEGIN PRIVATE KEY-----\n")
    done = hub.hubctl("push", "forget")
    assert done.returncode == 0, done.stderr
    order = hub.asked()
    made = order.index(f"install -d -m 0700 -o 10001 -g 10001 {apns}")
    started = next(i for i, line in enumerate(order) if "up -d --force-recreate api" in line)
    assert made < started  # there, and the API's own, before Docker looks for it
    assert apns.is_dir() and list(apns.iterdir()) == [] and mode(apns) == "0o700"
