"""Audit of 2026-11-29, 4.2: nothing asks the database on the server's own loop. The loop carries every
screen's stream and every answer that is on its way out: a call to the database made there holds all of
them up for as long as the database takes, and for half a minute when it does not answer at all. Two calls
still read a setting there: every screen's wait for desk-phone answers, and Twilio's calls about a text."""

from __future__ import annotations

import asyncio
from typing import Any

from fastapi import FastAPI
from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.api.screens import SCREEN
from pos.identity.screens import EnrolledScreens, ScreenKeys
from pos.identity.staff import Directory, Staff
from pos.identity.tokens import Tokens
from pos.menu.service import MenuService, load_definitions
from pos.settings import SettingStore
from pos.sync.oplog import OpStore

from .conftest import office
from .printing.test_search_targets import DOCKER, Asked
from .test_keys import SUSHI_KEY, TEST_KEY, token, wired
from .test_text_way import TWIML, Calling, Rig, row, sid


def read_on_the_loop(app: FastAPI) -> list[str]:
    """The settings the hub reads on the server's loop from now on, by name."""
    seen: list[str] = []
    real = app.state.settings.get

    def get(key: str) -> dict[str, Any]:
        try:
            asyncio.get_running_loop()
        except RuntimeError:
            return real(key)  # on a thread of its own: where a call to the database belongs
        seen.append(key)
        return real(key)

    app.state.settings.get = get
    return seen


def test_a_screen_waiting_for_desk_phone_answers_reads_no_setting_on_the_loop():
    settings = SettingStore()
    settings.put("desk_phones", {"links": [{"extension": "201", "device": "t1"}]})
    app = create_app(OpStore(), settings=settings)
    seen = read_on_the_loop(app)
    c = TestClient(app)
    answer = c.get("/phones/answered", params={"device": "t1"})
    assert answer.status_code == 200 and answer.json()["linked"] is True
    assert c.get("/phones/answered", params={"device": "t2"}).json()["linked"] is False
    assert seen == []


def test_twilio_s_call_about_a_text_is_checked_without_a_setting_read_on_the_loop(tmp_path):
    rig = Rig(tmp_path, Calling(row(1, "Can I order for pickup?")))
    word = rig.ready()
    seen = read_on_the_loop(rig.app)
    answer = rig.calls(word, MessageSid=sid(1))
    assert (answer.status_code, answer.content) == (200, TWIML)
    assert rig.calls(word, sign="f" * 32, MessageSid=sid(1)).status_code == 403  # and still checked
    assert seen == []


# --- review of PR #234: three more ------------------------------------------------------------------------------


def test_an_uploaded_spreadsheet_s_sender_is_checked_without_a_setting_read_on_the_loop():
    """`POST /admin/menu/workbook` reads its body as it comes, so it is an `async def`; who may change the
    menu is in the location's table of powers, a setting."""
    staff = Directory([Staff.with_pin("s3", "Mike", "manager", "9999")])
    menu = MenuService(load_definitions("example"))
    app = create_app(OpStore(), staff=staff, menu=menu, tokens=Tokens("test"), settings=SettingStore())
    c = TestClient(app)
    auth = office(c)
    sheet = c.get("/admin/menu/workbook", headers=auth).content
    seen = read_on_the_loop(app)
    dry = c.post("/admin/menu/workbook", content=sheet, headers=auth)
    assert dry.status_code == 200 and dry.json()["dry_run"] is True
    assert c.post("/admin/menu/workbook", content=sheet).status_code == 401  # and still checked
    assert seen == []


def test_a_key_typed_or_removed_for_an_account_reads_no_setting_on_the_loop():
    """Whether there is such an account is in the list of GloriaFood's accounts, a setting."""
    api, keys = wired()
    auth = token(api)
    added = api.post("/hub/online/accounts", json={"name": "Sushi site", "key": SUSHI_KEY}, headers=auth)
    sushi = added.json()["added"]
    seen = read_on_the_loop(api.app)
    assert api.put(f"/hub/keys/online:{sushi}", json={"key": TEST_KEY}, headers=auth).status_code == 200
    assert keys.data(f"online:{sushi}") == {"key": TEST_KEY}
    assert api.delete(f"/hub/keys/online:{sushi}", headers=auth).status_code == 200
    assert api.put("/hub/keys/online:zzzz", json={"key": TEST_KEY}, headers=auth).status_code == 404
    assert api.delete("/hub/keys/online:zzzz", headers=auth).status_code == 404
    assert seen == []


def test_a_search_for_printers_reads_the_printers_that_are_set_off_the_loop(monkeypatch):
    """The search looks on the networks of the printers already set, too: they are a setting."""
    asked = Asked(monkeypatch, own=DOCKER)
    settings = SettingStore()
    settings.put("printers", {"printers": [{"id": "wok", "station": "wok", "address": "10.27.1.50"}]})
    app = create_app(OpStore(), settings=settings)
    c = TestClient(app)
    mike = office(c)
    seen = read_on_the_loop(app)
    answer = c.post("/print/discover", json={}, headers=mike)
    assert answer.status_code == 200, answer.text
    assert asked.searched == [(["10.27.1.0/24"], 9100)]  # the network of the printer that is set
    assert seen == []


class Asking(EnrolledScreens):
    """A list of screens that says, as one kept in the database does, whether it has a screen at hand, and
    remembers where it was asked: on the server's loop, or on a thread."""

    def __init__(self) -> None:
        super().__init__()
        self.handy = False
        self.on_the_loop: list[str] = []

    def at_hand(self, screen_id: str) -> bool:
        return self.handy

    def _where(self, what: str) -> None:
        try:
            asyncio.get_running_loop()
        except RuntimeError:
            return
        self.on_the_loop.append(what)

    def standing(self, screen_id: str) -> str | None:
        self._where("standing")
        return super().standing(screen_id)

    def heard(self, screen_id: str) -> None:
        self._where("heard")
        super().heard(screen_id)


def gated() -> tuple[TestClient, Asking, dict[str, str]]:
    screens = Asking()
    keys = ScreenKeys("the location")
    app = create_app(OpStore(), settings=SettingStore(), screens=screens, screen_keys=keys)
    c = TestClient(app)
    screens.enroll("s1", "ipad1", "office")
    made, _ = keys.issue("s1", "ipad1")
    return c, screens, {SCREEN: made}


def test_the_gate_asks_the_list_of_screens_off_the_loop_when_it_would_ask_the_database():
    # Audit of 2026-12-09, second pass: the gate read the list (and wrote when a screen was last heard
    # from) on the loop, at every call it was due, and every screen's calls stalled behind it.
    c, screens, sent = gated()
    assert c.get("/devices", headers=sent).status_code == 200
    assert screens.get("s1").seen_ms is not None  # it was asked, and heard the screen
    assert screens.on_the_loop == []


def test_the_gate_reads_a_list_it_has_at_hand_on_the_loop_without_a_thread():
    c, screens, sent = gated()
    screens.handy = True
    assert c.get("/devices", headers=sent).status_code == 200
    assert screens.on_the_loop == ["standing", "heard"]
