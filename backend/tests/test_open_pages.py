"""What a manager reads is not read without a manager's session (docs/security.md, "Who may read what").

The voids and discounts with who made them, the pictures taken at the screens, the texts the hub sent to
customers and the whole log of operations as it was written were answered to whoever asked. Each now takes
the session the back office gives (`POST /admin/session`): the report of adjustments from whoever holds
`reports`, the pictures from whoever holds `history` (they are a check's history), the texts and the log
from a manager."""

from __future__ import annotations

import pytest
from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.identity.photos import EventPhoto, PhotoStore
from pos.messaging import LogMessenger, Message
from pos.settings import SettingStore
from pos.sync.oplog import OpStore

from .conftest import office

JPEG = b"\xff\xd8\xff\xe0" + b"\x00" * 100 + b"\xff\xd9"
TEXT = Message(to="+1 781 555 0142", body="Your order 12 is ready, Linda", locale="en", order_id="o1", kind="ready")

PAGES = {
    "/reports/adjustments": "reports",
    "/events/photos": "history",
    "/events/photos/p1": "history",
    "/messages": "settings",
    "/ops": "settings",
}
"""What was open, and the power that reads it now (`settings`: a manager or an owner, and nobody else)."""


def hub() -> TestClient:
    photos, messenger = PhotoStore(), LogMessenger()
    photos.put(EventPhoto("p1", "t1", "op1", "void", "s1", 1.0, JPEG))
    messenger.send(TEXT)
    return TestClient(create_app(OpStore(), photos=photos, messenger=messenger, settings=SettingStore()))


def signed_in(c: TestClient, staff_id: str, name: str, role: str) -> dict[str, str]:
    """The header of a back-office session of that person, however they came by one."""
    token, _ = c.app.state.tokens.issue(staff_id, name, role)
    return {"authorization": f"Bearer {token}"}


def refusal(answer) -> tuple[int, str]:
    return answer.status_code, answer.json()["detail"]["error"]


@pytest.mark.parametrize("path", PAGES)
def test_nobody_reads_it_without_a_session(path):
    c = hub()
    assert refusal(c.get(path)) == (401, "sign_in")
    assert refusal(c.get(path, headers={"authorization": "Bearer made-up"})) == (401, "sign_in")
    # a manager's PIN typed for one void on one check is that, and no session
    approval = c.post("/approvals", json={"device": "t1", "pin": "9999", "purpose": "void", "order_id": "o1"})
    assert refusal(c.get(path, headers={"authorization": f"Bearer {approval.json()['approval']}"})) == (401, "sign_in")


@pytest.mark.parametrize("path", PAGES)
def test_a_manager_reads_it_and_a_server_does_not(path):
    c = hub()
    answer = c.get(path, headers=signed_in(c, "s1", "Amy", "server"))
    assert refusal(answer) == (403, "not_allowed")
    assert answer.json()["detail"]["power"] == PAGES[path]
    assert c.get(path, headers=office(c)).status_code == 200
    # a session of somebody who is not on the staff (any more) opens nothing
    assert refusal(c.get(path, headers=signed_in(c, "o1", "Mei", "owner"))) == (401, "sign_in")


def test_what_the_pages_say_is_what_they_said():
    c = hub()
    manager = office(c)
    assert c.get("/events/photos/p1", headers=manager).content == JPEG
    assert [p["photo_id"] for p in c.get("/events/photos", headers=manager).json()["photos"]] == ["p1"]
    assert c.get("/messages", headers=manager).json()["messages"] == [TEXT.as_json()]
    assert c.get("/reports/adjustments", headers=manager).json()["voids"] == []
    assert c.get("/events/photos/nope", headers=manager).status_code == 404
    opened = {"op_id": "a", "order_id": "o1", "hlc": "1700000000000-0000-t1", "device": "t1", "kind": "create"}
    said = {"table": 4, "customer_name": "Linda"}
    assert c.post("/orders/o1/ops", json=[{**opened, "data": said}]).status_code == 202
    log = c.get("/ops", headers=manager).json()
    assert [op["op_id"] for op in log["ops"]] == ["a"] and log["cursor"] == 1


def test_who_the_location_hands_a_power_to_reads_what_it_covers_and_no_more():
    c = hub()
    table = {"roles": {"reports": ["host"], "history": ["server"]}}
    assert c.put("/settings/powers", json=table, headers=office(c)).status_code == 200
    holly, amy = signed_in(c, "s4", "Holly", "host"), signed_in(c, "s1", "Amy", "server")
    assert c.get("/reports/adjustments", headers=holly).status_code == 200
    assert c.get("/events/photos", headers=holly).status_code == 403
    assert c.get("/events/photos/p1", headers=amy).status_code == 200
    assert c.get("/reports/adjustments", headers=amy).status_code == 403
    # the texts to customers stay with the managers, whatever the table says
    assert c.get("/messages", headers=holly).status_code == 403
    assert c.get("/messages", headers=amy).status_code == 403
    # and so does the log of every operation, which no screen reads: a check's history is read by the check
    assert c.get("/ops", headers=amy).status_code == 403


def test_a_picture_is_still_handed_in_by_a_screen_nobody_signed_in_on():
    # a screen sends the picture of a wrong PIN: there is nobody signed in to send it as
    c = hub()
    body = {"photo_id": "p2", "device": "t1", "event": "signin_failed", "jpeg_b64": "/9j/4AAQ"}
    assert c.post("/events/photos", json=body).status_code == 202


def test_the_hubs_log_names_no_customer_and_none_of_their_text(caplog):
    with caplog.at_level("INFO", logger="pos.messaging"):
        LogMessenger().send(TEXT)
    assert len(caplog.records) == 1
    said = caplog.text
    assert "ready" in said and "o1" in said  # which kind of text, about which order
    assert "555" not in said and "0142" not in said and "Linda" not in said and "Your order" not in said
