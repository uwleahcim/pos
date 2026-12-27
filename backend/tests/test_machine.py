"""What a manager is told of the hub's machine (`GET /hub/machine`): the note its watch leaves beside the hub
(`hubctl watch run`, tests/hub/test_machine_note.py), read and judged (docs/hub-operations.md, "What a manager
sees of it in the app")."""

from __future__ import annotations

import json
import time
from pathlib import Path
from typing import Any

import pytest
from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.sync.oplog import OpStore

from .conftest import office, server

DAY = 86_400


@pytest.fixture
def folder(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> Path:
    monkeypatch.setenv("POS_MACHINE_DIR", str(tmp_path))
    return tmp_path


def note(folder: Path, **what: Any) -> None:
    """The note as the watch writes it, a hub that is well unless the test says otherwise."""
    now = int(time.time())
    said = {
        "v": 1,
        "at": now - 40,
        "disk": {"used": 34, "full": False},
        "backup": {"nightly": True, "at": now - 8 * 3600, "old": False, "read_back": True},
        "copy": {"to": 1, "at": now - 900, "old": False},
        "again": [],
    }
    for name, value in what.items():
        said[name] = {**said[name], **value} if isinstance(value, dict) else value  # type: ignore[dict-item]
    (folder / "state.json").write_text(json.dumps(said))


def again(*days_ago: float, why: str = "stopped") -> list[dict[str, Any]]:
    now = int(time.time())
    return [{"at": now - int(days * DAY), "away": 4, "why": why} for days in days_ago]


def told() -> dict[str, Any]:
    api = TestClient(create_app(OpStore()))
    answer = api.get("/hub/machine", headers=office(api))
    assert answer.status_code == 200, answer.text
    return answer.json()


def test_a_hub_that_is_well(folder):
    note(folder)
    said = told()
    assert (said["known"], said["watched"], said["trouble"]) == (True, True, [])
    assert (said["disk_used"], said["nightly"], said["again"]) == (34, True, [])
    assert abs(said["backup_ms"] - (time.time() - 8 * 3600) * 1000) < 5000
    assert said["copies"] == 1 and abs(said["copy_ms"] - (time.time() - 900) * 1000) < 5000


@pytest.mark.parametrize(
    ("what", "trouble"),
    [
        ({"disk": {"used": 91, "full": True}}, ["disk_full"]),
        ({"backup": {"old": True}}, ["backup_old"]),
        ({"backup": {"old": True, "at": None}}, ["no_backup"]),
        ({"backup": {"read_back": False}}, ["backup_unreadable"]),
        ({"backup": {"read_back": None}}, []),
        ({"copy": {"old": True}}, ["copy_old"]),
        ({"copy": {"old": True, "at": None}}, ["copy_old"]),
        (
            {"disk": {"full": True}, "backup": {"old": True, "read_back": False}, "copy": {"old": True}},
            ["backup_old", "backup_unreadable", "copy_old", "disk_full"],
        ),
    ],
)
def test_what_is_wrong_is_named(folder, what, trouble):
    note(folder, **what)
    assert told()["trouble"] == trouble


@pytest.mark.parametrize(
    ("copy", "copies"),
    [
        ({"to": 0, "at": None, "old": False}, 0),  # nobody asked for any: said, and no trouble
        ({"to": 2, "at": None, "old": False}, 2),  # the first is on its way
        (None, None),  # a hub whose hubctl knows of none
        ("odd", None),
        ({"to": "two", "at": "now", "old": 1}, None),
    ],
)
def test_where_no_copy_has_got_to_yet(folder, copy, copies):
    note(folder)
    said = json.loads((folder / "state.json").read_text())
    (folder / "state.json").write_text(json.dumps({**said, "copy": copy}))
    assert (told()["copies"], told()["copy_ms"], told()["trouble"]) == (copies, None, [])


def test_a_start_is_told_for_a_week_and_is_no_trouble_by_itself(folder):
    note(folder, again=again(0.1, 6.5, 8, 30))
    said = told()
    assert [(once["away_min"], once["why"]) for once in said["again"]] == [(4, "stopped")] * 2
    assert abs(said["again"][0]["at_ms"] - (time.time() - 0.1 * DAY) * 1000) < 5000
    assert said["trouble"] == []


def test_three_in_a_week_are(folder):
    note(folder, again=again(0.1, 2, 6.5))
    assert told()["trouble"] == ["often"]


def test_a_computer_that_sleeps_under_the_hub_is_trouble_the_first_time(folder):
    """It sleeps again tomorrow: one setting ends that. Two days without, and the setting is believed."""
    note(folder, again=again(0.5, why="asleep"))
    assert told()["trouble"] == ["asleep"]
    note(folder, again=again(2.1, why="asleep"))
    said = told()
    assert (said["trouble"], [once["why"] for once in said["again"]]) == ([], ["asleep"])


def test_a_week_of_nights_asleep_is_said_once_and_not_as_a_hub_that_stops(folder):
    note(folder, again=again(0.4, 1.4, 2.4, 3.4, why="asleep") + again(3.5, 4.5))
    assert told()["trouble"] == ["asleep"]
    note(folder, again=again(0.4, 1.4, why="asleep") + again(3, 3.5, 4.5))
    assert told()["trouble"] == ["often", "asleep"]


def test_a_note_nobody_writes_any_more_says_nothing_but_that(folder):
    """The watch is off, or the hub went back to a version without it. How the disk was then is not how it is."""
    note(folder, at=int(time.time()) - 3600, disk={"used": 99, "full": True}, again=again(0.1, 1, 2))
    said = told()
    assert (said["known"], said["watched"], said["trouble"], said["again"]) == (True, False, [], [])
    assert (said["disk_used"], said["backup_ms"], said["copies"], said["copy_ms"]) == (None,) * 4


def test_no_note_on_a_hub_that_should_have_one(folder):
    assert (told()["known"], told()["watched"]) == (True, False)


def test_a_backend_that_is_no_hub_has_nothing_to_say(monkeypatch):
    """In the cloud and on a bench nobody watches a machine, and nobody is told that nobody does."""
    monkeypatch.delenv("POS_MACHINE_DIR", raising=False)
    said = told()
    assert (said["known"], said["watched"], said["trouble"]) == (False, False, [])


@pytest.mark.parametrize(
    "written",
    ["", "{", "[]", '"x"', "null", '{"at": "soon"}', '{"at": true}', '{"at": 1e400}', "\x00" * 50, '{"at": 9e18}'],
)
def test_a_note_nobody_can_read_is_no_note(folder, written):
    (folder / "state.json").write_text(written)
    assert (told()["known"], told()["watched"], told()["trouble"]) == (True, False, [])


def test_a_note_with_odd_things_in_it_is_read_as_far_as_it_goes(folder):
    now = int(time.time())
    odd = {
        "at": now,
        "disk": "full",
        "backup": [1],
        "again": [7, {"at": "x"}, {"at": now - 60, "away": 5, "why": "mute"}],
    }
    (folder / "state.json").write_text(json.dumps(odd))
    said = told()
    assert (said["watched"], said["disk_used"], said["backup_ms"], said["nightly"]) == (True, None, None, False)
    assert [once["why"] for once in said["again"]] == ["mute"] and said["trouble"] == []


def test_a_folder_where_the_note_should_be(folder):
    (folder / "state.json").mkdir()
    assert told()["watched"] is False


def test_only_a_manager_is_told(folder):
    note(folder)
    api = TestClient(create_app(OpStore()))
    assert api.get("/hub/machine", headers=server(api)).status_code == 403
