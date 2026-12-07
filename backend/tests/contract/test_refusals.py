"""The words the hub refuses with, in one list and held (docs/refusals.md).

The list is `pos/api/refusals.py`, and every refusal a test is given is read against it
(`tests/refusals.py`, on from `tests/conftest.py`). Here is what holds the arrangement itself:

- every word the source writes beside `"error":` is listed, so a refusal no test happens to meet is listed
  too, and where the source says the status beside the word it is a status the list gives;
- every word a part of the hub raises its own refusal with (`Refused("last_manager", ...)`), which a route
  hands on as it came (`{"error": err.code}`), is listed as well, met by a test or not;
- every listed word is written somewhere in the source, so the list names no word the hub cannot say;
- the reading finds a word that is not listed and a status that is not, in each of the three places a word
  is said, and leaves alone an answer that says no word;
- a hub's refusals are read as any test is given them;
- and the list is written out for the app (`apps/pos_app/test/refusals.json`), which holds the words it
  matches, and the refusals its pretend hub gives, to it.
"""

from __future__ import annotations

import json
import os
import re
from typing import Any

import pytest

from pos.api.refusals import AT_THE_DOOR, REFUSALS, REFUSED_OPERATIONS

from .. import refusals
from ..hub.rig import REPO
from ..orders.test_adjustments import payload
from ..orders.test_menu_orders import client
from ..refusals import READ, wrong

SOURCE = REPO / "backend" / "src" / "pos"
THE_LIST = SOURCE / "api" / "refusals.py"
WORD = re.compile(r'"error":\s*"([a-z_]+)"')
RAISED = re.compile(r'HTTPException\(\s*(?:status_code=)?(\d{3}),\s*(?:detail=)?\{\s*"error":\s*"([a-z_]+)"')
HANDED_ON = re.compile(r'\bRefused\(\s*"([a-z_]+)"')

NEVER_SAID = {
    "bad_span": "the waste report answers `bad_value` for it (pos/api/waste.py)",
}
"""Words a part of the hub raises its own refusal with that no route hands on, and what is answered instead."""


def written() -> dict[str, str]:
    """The hub's source but the list itself, by file."""
    return {
        str(path.relative_to(SOURCE)): path.read_text(encoding="utf-8")
        for path in sorted(SOURCE.rglob("*.py"))
        if path != THE_LIST
    }


def every_word() -> set[str]:
    return set(REFUSALS) | REFUSED_OPERATIONS | set(AT_THE_DOOR)


# --- the list and the source ------------------------------------------------------------------------------


def test_every_word_the_source_writes_is_listed():
    said = {(word, name) for name, text in written().items() for word in WORD.findall(text)}
    assert len(said) > 150  # the reading of the source finds them
    unlisted = sorted((word, name) for word, name in said if word not in every_word())
    assert unlisted == [], "words the source refuses with that pos/api/refusals.py does not list"


def test_where_the_source_says_the_status_it_is_one_the_list_gives():
    raised = {(word, int(status), name) for name, text in written().items() for status, word in RAISED.findall(text)}
    assert len(raised) > 150
    other = sorted((word, status, name) for word, status, name in raised if status not in REFUSALS.get(word, ()))
    assert other == [], "refusals raised with a status that REFUSALS does not give for the word"


def test_every_word_a_part_of_the_hub_refuses_with_is_listed():
    """About one word in three is not written beside `"error":`. The time clock, the waitlist, bookings,
    notes, waste, texts and the staff list each raise a refusal of their own with its word
    (`Refused("last_manager", ...)`), and their routes hand the word on as it came (`{"error": err.code}`).
    A test that meets such a refusal holds its word and its status. Not every one is met, so the source is
    read for them all: the first reading found eight that no test of a route had met."""
    raised = {(word, name) for name, text in written().items() for word in HANDED_ON.findall(text)}
    assert len(raised) > 60
    unlisted = sorted((word, name) for word, name in raised if word not in REFUSALS and word not in NEVER_SAID)
    assert unlisted == [], "words a part of the hub refuses with that REFUSALS does not list"
    # what is said to be handed on by no route is still raised somewhere, and is not listed after all
    assert {word for word, _ in raised} >= set(NEVER_SAID) and not set(NEVER_SAID) & set(REFUSALS)


def test_every_listed_word_is_written_somewhere():
    """No word is listed that the source does not write at all."""
    everything = "\n".join(written().values())
    assert sorted(word for word in every_word() if f'"{word}"' not in everything) == []


def test_the_lists_are_three_and_each_word_comes_with_a_status_that_refuses():
    assert REFUSED_OPERATIONS and not REFUSED_OPERATIONS & set(REFUSALS)  # an operation is refused in its own words
    for words in (REFUSALS, AT_THE_DOOR):
        assert all(statuses and all(400 <= status < 600 for status in statuses) for statuses in words.values())
        assert all(list(statuses) == sorted(set(statuses)) for statuses in words.values())
        assert list(words) == sorted(words)  # by name, so a word is found and two people adding one do not collide
    assert all(re.fullmatch(r"[a-z]+(_[a-z0-9]+)*", word) for word in every_word())


# --- the reading ------------------------------------------------------------------------------------------


def test_a_refusal_whose_word_is_listed_with_its_status_is_let_through():
    before = dict(READ)
    assert wrong(404, {"detail": {"error": "unknown_order", "message": "no check has that id"}}) == []
    assert wrong(503, {"detail": {"error": "read_only"}}) == []
    assert wrong(401, {"error": "refused"}) == []  # at the door: one word, at the top
    assert wrong(202, {"accepted": [], "refused": [{"op_id": "a", "error": "invalid_line", "problems": []}]}) == []
    assert {
        word: READ[word] - before.get(word, 0) for word in ("unknown_order", "read_only", "refused", "invalid_line")
    } == {
        "unknown_order": 1,
        "read_only": 1,
        "refused": 1,
        "invalid_line": 1,
    }


@pytest.mark.parametrize(
    ("status", "body", "said"),
    [
        (404, {"detail": {"error": "no_such_thing"}}, "404 'no_such_thing': REFUSALS does not list the word"),
        (
            418,
            {"detail": {"error": "unknown_order"}},
            "418 'unknown_order': REFUSALS lists the word with 404 and not 418",
        ),
        (401, {"error": "go_away"}, "401 'go_away': AT_THE_DOOR does not list the word"),
        (500, {"error": "refused"}, "500 'refused': AT_THE_DOOR lists the word with 401 and not 500"),
        # a word of the routes is no word of the door, and the other way about
        (404, {"error": "unknown_order"}, "404 'unknown_order': AT_THE_DOOR does not list the word"),
        (
            202,
            {"refused": [{"op_id": "a", "error": "invalid_line"}, {"op_id": "b", "error": "unknown_order"}]},
            "an operation was refused with 'unknown_order', which REFUSED_OPERATIONS does not list",
        ),
    ],
)
def test_a_word_or_a_status_that_is_not_listed_is_said(status: int, body: Any, said: str):
    assert wrong(status, body) == [said]


@pytest.mark.parametrize(
    ("status", "body"),
    [
        (404, {"detail": "no such order"}),  # a line of text
        (404, {"detail": "Not Found"}),  # a path nothing serves
        (422, {"detail": [{"loc": ["body", 0, "hlc"], "msg": "Field required", "type": "missing"}]}),  # FastAPI's own
        (200, {"error": "paper out", "printer": "kitchen"}),  # an answer that went well and names an error it found
        (200, {"refused": 3}),
        (503, ["busy"]),
    ],
)
def test_an_answer_that_says_no_word_is_not_read(status: int, body: Any):
    before = dict(READ)
    assert wrong(status, body) == [] and READ == before


def test_a_hubs_refusals_are_read_as_a_test_is_given_them(monkeypatch):
    c = client()
    before = dict(READ)
    assert c.post("/orders/o1/ops", json=[{**payload("a", "create", 0, table="12"), "v": 99}]).status_code == 409
    sent = c.post(
        "/orders/o1/ops", json=[payload("a", "create", 0, table="12"), payload("b", "set_line", 1, line_id=7)]
    )
    assert [entry["error"] for entry in sent.json()["refused"]] == ["invalid_operation"]
    assert (READ["newer_op"], READ["invalid_operation"]) == (
        before.get("newer_op", 0) + 1,
        before.get("invalid_operation", 0) + 1,
    )

    # a word the list does not have fails the test that was refused with it, at the line that asked
    less = {word: statuses for word, statuses in REFUSALS.items() if word != "newer_op"}
    monkeypatch.setattr(refusals, "REFUSALS", less)
    with pytest.raises(AssertionError) as failed:
        c.post("/orders/o1/ops", json=[{**payload("c", "set_field", 2, guests=2), "v": 99}])
    assert "POST /orders/o1/ops refused with a word the hub does not list" in str(failed.value)
    assert "409 'newer_op': REFUSALS does not list the word" in str(failed.value)
    assert "pos/api/refusals.py" in str(failed.value)  # and what to do about it


# --- the list, for the app --------------------------------------------------------------------------------

FOR_THE_APP = REPO / "apps" / "pos_app" / "test" / "refusals.json"


def for_the_app() -> dict[str, Any]:
    """What the app's tests are given: the three lists as they are, each word with its statuses."""
    return {
        "refusals": {word: list(statuses) for word, statuses in REFUSALS.items()},
        "refused_operations": sorted(REFUSED_OPERATIONS),
        "at_the_door": {word: list(statuses) for word, statuses in AT_THE_DOOR.items()},
    }


def test_the_app_has_the_words_as_they_are_listed():
    now = json.dumps(for_the_app(), indent=1, sort_keys=True, ensure_ascii=True) + "\n"
    if os.environ.get("POS_ROUTES_WRITE"):
        FOR_THE_APP.write_text(now, encoding="utf-8")
    assert FOR_THE_APP.exists() and FOR_THE_APP.read_text(encoding="utf-8") == now, (
        "apps/pos_app/test/refusals.json is not the words the hub lists. "
        "POS_ROUTES_WRITE=1 pytest tests/contract/test_refusals.py writes it; then run the app's tests, "
        "which say whether the app still matches words the hub says (apps/pos_app/test/refusals_test.dart)."
    )
