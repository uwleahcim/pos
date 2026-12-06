"""Plain http and https on the hub (docs/tls.md): a screen takes the location's authority from its hub, and
once the location says so, a screen's call in plain http is turned away, but for what a screen asks before
it can speak https at all, the door's calls and the terminal's.

A call "over https" here is the test client's with an `https://` base: the hub knows the two apart by the
scheme the server puts in the call (`pos.serve`), as it does behind the real port."""

from __future__ import annotations

from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from pos.api.screens import SCREEN, TLS
from pos.tls import hub_tls

from .conftest import office
from .test_screens import Hub, key

pytestmark = pytest.mark.as_sent

ENV = {"POS_SECRET": "the-location-s-own-secret", "POS_KEYS_FILE": "/nowhere/at/all", "POS_NODE": "pos-hub1"}


class TlsHub(Hub):
    """A hub that serves https, as `pos.serve` leaves it: `state.tls` is what a screen is told."""

    def __init__(self, folder: Path, *, tls: bool = True) -> None:
        super().__init__()
        made = hub_tls(ENV, folder=folder)
        assert made is not None
        self.tls = made
        if tls:
            self.app.state.tls = made.answer()
        self.s = TestClient(self.app, base_url="https://testserver")

    def encrypted(self, on: bool, *, client: TestClient | None = None, headers: dict[str, str] | None = None):
        return (client or self.s).put(
            "/screens/rule", json={"encrypted_only": on}, headers={**self.manager, **(headers or {})}
        )


def test_a_screen_is_told_the_location_s_authority_by_its_hub(tmp_path: Path):
    hub = TlsHub(tmp_path)
    told = hub.c.get("/screens/tls")
    assert told.status_code == 200
    assert told.json()["ca"] == hub.tls.ca.pem and told.json()["port"] == 8443
    assert told.json()["fingerprint"] == hub.tls.ca.fingerprint and "pos-hub1" in told.json()["names"]
    me = hub.c.get("/screens/me").json()
    assert me["tls"] == told.json() and me["encrypted"] is False and me["encrypted_only"] is False
    assert hub.s.get("/screens/me").json()["encrypted"] is True
    made = hub.enroll("ipad1")
    assert made["tls"]["ca"] == hub.tls.ca.pem


def test_a_hub_that_serves_no_https_says_so(tmp_path: Path):
    hub = TlsHub(tmp_path, tls=False)
    answer = hub.c.get("/screens/tls")
    assert (answer.status_code, answer.json()["detail"]["error"]) == (404, "no_tls")
    assert hub.c.get("/screens/me").json()["tls"] is None
    assert hub.enroll("ipad1")["tls"] is None
    refused = hub.encrypted(True)
    assert (refused.status_code, refused.json()["detail"]["error"]) == (409, "no_tls")


def test_the_rule_is_turned_on_over_https_or_from_the_terminal(tmp_path: Path):
    hub = TlsHub(tmp_path)
    refused = hub.encrypted(True, client=hub.c)
    assert (refused.status_code, refused.json()["detail"]["error"]) == (409, "encrypted_first")
    assert hub.settings.get("screens")["encrypted_only"] is False
    answer = hub.encrypted(True)
    assert answer.status_code == 200, answer.text
    assert answer.json() == {"enrolled_only": False, "encrypted_only": True}, "the other rule is left as it was"
    # off from anywhere a manager's session reaches, as the other rule
    assert hub.encrypted(False).json()["encrypted_only"] is False
    terminal = {SCREEN: hub.keys.terminal()}
    assert hub.encrypted(True, client=hub.c, headers=terminal).status_code == 200


def test_turning_one_rule_leaves_the_other(tmp_path: Path):
    hub = TlsHub(tmp_path)
    made = hub.enroll("ipad1")
    assert hub.encrypted(True).status_code == 200
    on = hub.s.put("/screens/rule", json={"enrolled_only": True}, headers={**hub.manager, **key(made)})
    assert on.json() == {"enrolled_only": True, "encrypted_only": True}
    # an app older than the second rule sends the first alone
    off = hub.s.put("/screens/rule", json={"enrolled_only": False}, headers={**hub.manager, **key(made)})
    assert off.json() == {"enrolled_only": False, "encrypted_only": True}


def test_with_the_rule_on_plain_http_is_turned_away_and_told_why(tmp_path: Path):
    hub = TlsHub(tmp_path)
    made = hub.enroll("ipad1")
    assert hub.encrypted(True).status_code == 200
    for answer in (
        hub.c.get("/menu"),
        hub.c.get("/devices", headers=key(made)),  # an enrolled screen's key is no way past it
        hub.c.post("/signin", json={"device": "ipad1", "pin": "1111"}),
        hub.c.post("/admin/session", json={"pin": "9999"}),  # nor a PIN: that is what is kept off the wire
        hub.c.post("/screens/enroll", json={"device": "ipad2"}, headers=hub.manager),
    ):
        assert answer.status_code == 403, answer.text
        assert answer.json()["detail"]["error"] == "use_https" and answer.headers.get(TLS) == "required"
    # over https everything is as before
    assert hub.s.get("/menu").status_code == 200
    assert hub.s.get("/devices", headers=key(made)).status_code == 200
    assert office(hub.s)


def test_what_plain_http_still_reaches_with_the_rule_on(tmp_path: Path):
    """What a screen asks before it can speak https, the door's calls and the terminal."""
    hub = TlsHub(tmp_path)
    assert hub.encrypted(True).status_code == 200
    assert hub.c.get("/health").status_code == 200
    assert hub.c.get("/screens/tls").status_code == 200
    me = hub.c.get("/screens/me").json()
    assert me["encrypted_only"] is True and me["tls"]["ca"] == hub.tls.ca.pem
    for method, path in (("POST", "/online/push"), ("POST", "/twilio/word/text")):
        answer = hub.c.request(method, path)
        assert answer.headers.get(TLS) is None, path
    assert hub.c.get("/devices", headers={SCREEN: hub.keys.terminal()}).status_code == 200


def test_a_hub_without_https_has_no_rule_to_keep(tmp_path: Path):
    """The rule stored, and the hub then started with no certificate (the secret gone): plain http is all it
    has, and it is not shut."""
    hub = TlsHub(tmp_path)
    assert hub.encrypted(True).status_code == 200
    del hub.app.state.tls
    assert hub.c.get("/menu").status_code == 200
