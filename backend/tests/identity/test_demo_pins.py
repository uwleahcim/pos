"""The PINs printed in the guide sign nobody in, unless the hub is told it is a demo (docs/staff.md, "The demo
PINs").

Amy 1111, Ben 2222, Holly 3333 and Mike 9999 are in this repository's guides: anybody who read them was a
manager on any hub that named no staff of its own. The people stay (their ids are in the tables, the hours and
the history), their PINs from the guide stop: `POS_DEMO=1` in the hub's own file keeps them, for a bench or a
show. The way in is the one for a manager who forgot their PIN: `sudo hubctl staff pin Mike`."""

from __future__ import annotations

import asyncio
import io

import pytest
from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.api.staff import use_staff
from pos.identity import staffctl
from pos.identity.staff import DEMO_PINS, Staff, demo_allowed, staff_from_env
from pos.identity.staff_list import Member, StaffList, StaffStore
from pos.sync.oplog import OpStore

from ..conftest import office
from ..test_staff_api import one_look


@pytest.fixture
def no_demo(monkeypatch):
    """A hub as it is installed: nobody told it that it is a demo, and its own file names no staff."""
    monkeypatch.delenv("POS_DEMO", raising=False)
    monkeypatch.delenv("POS_STAFF", raising=False)


def hub() -> TestClient:
    return TestClient(create_app(OpStore()))


def sign_in(c: TestClient, pin: str, device: str = "t1"):
    return c.post("/signin", json={"device": device, "pin": pin})


def test_the_guides_pins(no_demo, monkeypatch):
    assert DEMO_PINS == {"s1": "1111", "s2": "2222", "s3": "9999", "s4": "3333"}
    assert demo_allowed() is False
    for word in ("1", "true", "yes", "on", " 1 "):
        monkeypatch.setenv("POS_DEMO", word)
        assert demo_allowed() is True
    for word in ("", "0", "no", "off", "false"):
        monkeypatch.setenv("POS_DEMO", word)
        assert demo_allowed() is False


def test_on_a_hub_that_was_not_told_it_is_a_demo_they_sign_nobody_in(no_demo):
    c = hub()
    for n, pin in enumerate(DEMO_PINS.values()):
        answer = sign_in(c, pin, f"t{n}")
        assert answer.status_code == 401, answer.text
        said = answer.json()["detail"]
        assert said["error"] == "demo_pin"
        assert "hubctl staff pin" in said["message"] and pin not in said["message"]
    # neither at the back office's door nor for an approval
    assert c.post("/admin/session", json={"device": "office", "pin": "9999"}).status_code == 401
    approve = {"device": "t9", "pin": "9999", "purpose": "void", "order_id": "o1"}
    assert c.post("/approvals", json=approve).status_code == 401
    # a PIN nobody ever had is a wrong PIN, as before
    assert sign_in(c, "0000", "t8").json()["detail"] == {"error": "unknown_credential"}


def test_the_people_stay_for_the_tables_the_hours_and_the_history(no_demo):
    c = hub()
    assert [(p["staff_id"], p["name"], p["role"]) for p in c.get("/staff").json()["staff"]] == [
        ("s1", "Amy", "server"),
        ("s2", "Ben", "bartender"),
        ("s3", "Mike", "manager"),
        ("s4", "Holly", "host"),
    ]
    assert c.app.state.staff_list.source() == "demo"


def test_a_hub_told_it_is_a_demo_signs_them_in_as_it_did(no_demo, monkeypatch):
    monkeypatch.setenv("POS_DEMO", "1")
    c = hub()
    assert sign_in(c, "9999").json()["name"] == "Mike"
    assert sign_in(c, "1111").json()["name"] == "Amy"
    assert c.post("/admin/session", json={"device": "office", "pin": "9999"}).status_code == 200


def test_the_hubs_terminal_gives_one_a_pin_of_their_own_and_they_give_the_rest(no_demo):
    c = hub()
    out = io.StringIO()
    assert staffctl.main(["pin", "Mike"], staff=c.app.state.staff_list, stdin=io.StringIO("4071\n"), out=out) == 0
    use_staff(c.app)  # the hub finds a change of the staff within the minute
    assert sign_in(c, "4071").json()["name"] == "Mike"
    assert sign_in(c, "9999", "t2").json()["detail"]["error"] == "demo_pin"  # his old one from the guide
    assert sign_in(c, "1111", "t3").json()["detail"]["error"] == "demo_pin"  # Amy has none of her own yet
    # Mike gives Amy hers in the app
    mike = office(c, pin="4071")
    assert c.put("/hub/staff/s1", json={"pin": "5512"}, headers=mike).status_code == 200
    assert sign_in(c, "5512", "t4").json()["name"] == "Amy"
    # and the page says how many are left with none
    said = c.get("/hub/staff", headers=mike).json()
    assert (said["demo_pins"], said["demo"]) == (2, False)


def test_a_list_kept_in_the_app_holds_the_same(no_demo, monkeypatch):
    # the list was taken over while the hub was a demo: Ben still has the guide's PIN, Mike his own
    monkeypatch.setenv("POS_DEMO", "1")
    c = hub()
    mike = office(c)
    assert c.put("/hub/staff/s3", json={"pin": "4071"}, headers=mike).status_code == 200
    assert c.app.state.staff_list.source() == "app"
    assert sign_in(c, "2222").json()["name"] == "Ben"
    monkeypatch.delenv("POS_DEMO")
    use_staff(c.app)  # as when the hub starts without the line
    assert sign_in(c, "2222", "t2").json()["detail"]["error"] == "demo_pin"
    assert sign_in(c, "4071", "t3").json()["name"] == "Mike"


def test_a_hubs_own_list_is_not_the_guides_whatever_its_pins(no_demo, monkeypatch):
    monkeypatch.setenv("POS_STAFF", "o1:Mei:owner:9999,k1:Kai:kitchen:1111")
    c = hub()
    assert sign_in(c, "9999").json()["name"] == "Mei"
    assert sign_in(c, "1111").json()["name"] == "Kai"


def test_the_hub_says_at_its_start_that_nobody_can_sign_in_and_how(no_demo, caplog):
    with caplog.at_level("WARNING"):
        hub()
    said = " ".join(record.getMessage() for record in caplog.records)
    assert "hubctl staff pin" in said and "POS_DEMO" in said
    assert not any(pin in said for pin in DEMO_PINS.values())


def test_hubctl_staff_says_the_guides_pins_do_not_sign_in(no_demo, monkeypatch):
    staff = StaffList(own=staff_from_env()[0], source="demo")
    out = io.StringIO()
    assert staffctl.main(["list"], staff=staff, out=out, environ={}) == 0
    said = out.getvalue()
    assert "no PIN that signs in" in said and "hubctl staff pin" in said
    assert "demo PIN, from the guide" not in said
    monkeypatch.setenv("POS_DEMO", "1")
    out = io.StringIO()
    staffctl.main(["list"], staff=staff, out=out, environ={"POS_DEMO": "1"})
    assert "demo PIN, from the guide" in out.getvalue() and "POS_DEMO=1" in out.getvalue()


def test_a_person_with_no_pin_matches_no_pin():
    nobody = Staff("s9", "Zed", "server", "", "")
    assert not nobody.pin_matches("") and not nobody.pin_matches("0000")


def test_a_pin_from_the_guide_is_nobodys_new_pin(no_demo, monkeypatch):
    c = hub()
    out = io.StringIO()
    # at the hub's terminal: Mike cannot take 9999 again, nor anybody else's from the guide
    for pin in ("9999", "1111"):
        assert staffctl.main(["pin", "Mike"], staff=c.app.state.staff_list, stdin=io.StringIO(pin + "\n"), out=out) == 1
    assert "guide" in out.getvalue() and "9999" not in out.getvalue()
    assert c.app.state.staff_list.source() == "demo"  # nothing was changed
    assert staffctl.main(["pin", "Mike"], staff=c.app.state.staff_list, stdin=io.StringIO("4071\n"), out=out) == 0
    use_staff(c.app)
    # nor in the app
    mike = office(c, pin="4071")
    refused = c.put("/hub/staff/s2", json={"pin": "3333"}, headers=mike)
    assert (refused.status_code, refused.json()["detail"]["error"]) == (422, "bad_value")
    assert "guide" in refused.json()["detail"]["message"] and "3333" not in refused.text
    added = c.post("/hub/staff", json={"name": "Kim", "role": "server", "pin": "2222"}, headers=mike)
    assert (added.status_code, added.json()["detail"]["error"]) == (422, "bad_value")
    # a hub told it is a demo takes them, as a bench always did
    monkeypatch.setenv("POS_DEMO", "1")
    assert c.put("/hub/staff/s3", json={"pin": "9999"}, headers=mike).status_code == 200


# --- a hub that cannot read its staff when it starts ---------------------------------------------------------------


class Away(StaffStore):
    """A staff list whose database does not answer, until it is `back`."""

    def __init__(self) -> None:
        super().__init__()
        self.back = False

    def all(self) -> list[Member]:
        if not self.back:
            raise ConnectionError("the database does not answer")
        return super().all()


def hub_that_cannot_read_its_staff(monkeypatch) -> tuple[TestClient, Away]:
    """The hub as it is installed (it makes its own staff list), with the list's database away at the start."""
    store = Away()
    monkeypatch.setattr("pos.api.app.default_staff_store", lambda: store)
    return hub(), store


def test_a_hub_that_cannot_read_its_staff_at_the_start_takes_no_pin_from_the_guide(no_demo, monkeypatch):
    c, _ = hub_that_cannot_read_its_staff(monkeypatch)
    for n, pin in enumerate(DEMO_PINS.values()):
        answer = sign_in(c, pin, f"t{n}")
        assert answer.status_code == 401, answer.text
    assert c.post("/admin/session", json={"device": "office", "pin": "9999"}).status_code == 401
    approve = {"device": "t9", "pin": "9999", "purpose": "void", "order_id": "o1"}
    assert c.post("/approvals", json=approve).status_code == 401
    # the people are there all the same, for the tables and the history
    assert [p["name"] for p in c.get("/staff").json()["staff"]] == ["Amy", "Ben", "Mike", "Holly"]


def test_a_hub_told_it_is_a_demo_starts_with_the_guides_pins_whether_it_can_read_its_staff_or_not(
    no_demo, monkeypatch
):
    monkeypatch.setenv("POS_DEMO", "1")
    c, _ = hub_that_cannot_read_its_staff(monkeypatch)
    assert sign_in(c, "9999").json()["name"] == "Mike"


def test_a_hub_with_staff_of_its_own_starts_with_them_whether_it_can_read_its_list_or_not(no_demo, monkeypatch):
    monkeypatch.setenv("POS_STAFF", "o1:Mei:owner:9999,k1:Kai:kitchen:1111")
    c, _ = hub_that_cannot_read_its_staff(monkeypatch)
    assert sign_in(c, "9999").json()["name"] == "Mei"
    assert sign_in(c, "1111").json()["name"] == "Kai"


def test_once_the_list_answers_the_hub_puts_it_in_force_even_when_nothing_is_kept_in_it(no_demo, monkeypatch):
    c, store = hub_that_cannot_read_its_staff(monkeypatch)
    store.back = True  # the database is there now, and no manager ever changed the staff: it holds nobody
    asyncio.run(one_look(c.app, within=3.0))  # raises when the hub never looks at what the list holds
    assert c.app.state.staff_mark == store.mark() == ""
    answer = sign_in(c, "9999")
    assert (answer.status_code, answer.json()["detail"]["error"]) == (401, "demo_pin")
    assert "hubctl staff pin" in answer.json()["detail"]["message"]


def test_once_the_list_answers_the_people_kept_in_it_sign_in(no_demo, monkeypatch):
    c, store = hub_that_cannot_read_its_staff(monkeypatch)
    store.back = True
    out = io.StringIO()  # at the hub's terminal, meanwhile
    assert staffctl.main(["pin", "Mike"], staff=c.app.state.staff_list, stdin=io.StringIO("4071\n"), out=out) == 0
    assert sign_in(c, "4071").status_code == 401, "not yet"
    asyncio.run(one_look(c.app, within=3.0))
    assert sign_in(c, "4071", "t2").json()["name"] == "Mike"
    assert sign_in(c, "1111", "t3").json()["detail"]["error"] == "demo_pin"
