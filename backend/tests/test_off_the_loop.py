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
from pos.settings import SettingStore
from pos.sync.oplog import OpStore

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
