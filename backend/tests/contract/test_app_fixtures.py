"""The answers the app's tests are written against are answers the hub gives (deep review of 2026-12-06, "The
API contract: held by hand").

The app's screen tests read a pretend hub's answers from `apps/pos_app/test/fixtures/*.json`: a check, the
floor, the menu and two dishes. They were written by hand, and nothing held them to the hub: `routes.txt`
held what each call takes, and no call said what it gives. So a field the hub renamed kept its old name in
the fixture, the app's tests went on passing against it, and the screen showed a blank on a tablet. (The
five calls declare their answers now, `pos/api/answers/`: that holds the hub to what it says it gives, and
this test holds the app's fixtures to what the hub gives.)

Here a hub with the restaurant's menu is asked each of those calls, and every field a fixture has must be
in the hub's answer, as the same kind of thing (a string, a number, a list, ...). The hub may say more than
a fixture does (the app skips what it does not read); a fixture may not say what the hub does not.

When a test here fails, the hub's answer changed under a name the app's tests use: change the fixture with
it (and the app's parsing, `lib/api/` and `lib/menu.dart`), or keep the old name in the answer.
"""

from __future__ import annotations

import json
from typing import Any

import pytest

from ..hub.rig import REPO
from ..orders.test_menu_orders import GTC_QUART, client, payload

FIXTURES = REPO / "apps" / "pos_app" / "test" / "fixtures"

BY_ID = {"floor": {".status"}}
"""Where an answer is a map under ids of the restaurant's own (the checks of each table, by the table's id):
what stands under any id in the fixture is held to what stands under any id in the hub's answer."""

OLDER = {
    "check": {
        ".lines[].modifiers[]": "a hub before modifiers had prices gave each as its label alone, and the app "
        "still reads that (CheckModifier.fromJson); today's hub gives label, price, amount and depth",
    },
}
"""Fields a fixture has in a shape an older hub gave and the app reads on purpose. Each says why; a new line
here is a decision, not a way to get the test to pass."""


def kind(value: Any) -> str:
    if value is None:
        return "null"
    if isinstance(value, bool):
        return "bool"
    if isinstance(value, int | float):
        return "number"
    if isinstance(value, str):
        return "string"
    return "list" if isinstance(value, list) else "map"


def fields(value: Any, by_id: set[str] | frozenset[str] = frozenset(), at: str = "") -> dict[str, set[str]]:
    """Every field of an answer by its path (`.lines[].qty`), with the kinds of thing found there. The
    members of a list share one path (`[]`), and so do the entries of a map by id (`.*`)."""
    found: dict[str, set[str]] = {}

    def note(path: str, inner: Any) -> None:
        found.setdefault(path, set()).add(kind(inner))
        for deeper, kinds in fields(inner, by_id, path).items():
            found.setdefault(deeper, set()).update(kinds)

    if isinstance(value, dict):
        for name, inner in value.items():
            note(f"{at}.*" if at in by_id else f"{at}.{name}", inner)
    elif isinstance(value, list):
        for inner in value:
            note(f"{at}[]", inner)
    return found


def strays(fixture: Any, answer: Any, by_id: set[str] | frozenset[str] = frozenset()) -> list[str]:
    """What `fixture` says that `answer` does not: a field the hub does not give, or gives as another kind
    of thing. A field that is null on either side fits any kind (the hub leaves a seat or a station empty)."""
    mine, hubs = fields(fixture, by_id), fields(answer, by_id)
    out = []
    for path, kinds in sorted(mine.items()):
        if path not in hubs:
            out.append(f"{path}: the hub gives no such field")
        elif not (kinds - {"null"} <= hubs[path] or hubs[path] == {"null"}):
            out.append(f"{path}: {'/'.join(sorted(kinds))} in the fixture, {'/'.join(sorted(hubs[path]))} from the hub")
    return out


@pytest.fixture(scope="module")
def answers() -> dict[str, Any]:
    """What a hub with the restaurant's menu answers once a table has a check of two courses, the first of
    them fired and the second held."""
    c = client()
    table = c.get("/floor").json()["tables"][0]["id"]
    roll = {"variant_id": "CALROLL:roll"}
    sent = c.post(
        "/orders/o1/ops",
        json=[
            payload("a", "create", 0, table=table, guests=4, server="Amy", order_type="dine_in"),
            payload("b", "add_line", 1, line_id="L1", item="?", seat=1, course="1", request=roll),
            payload("c", "add_line", 2, line_id="L2", item="?", seat=2, course="2", request=GTC_QUART),
            payload("d", "fire", 3, course="1"),
        ],
    )
    assert sent.status_code == 202 and not sent.json()["refused"], sent.text
    calls = {
        "check": "/orders/o1/check",
        "floor": "/floor",
        "menu": "/menu",
        "item_gtc": "/menu/items/GTC",
        "item_c5": "/menu/items/C5",
    }
    out = {}
    for name, path in calls.items():
        answer = c.get(path)
        assert answer.status_code == 200, f"{path}: {answer.text}"
        out[name] = answer.json()
    return out


def test_every_fixture_of_the_app_is_held_here(answers):
    """A fixture added to the app's tests gets its call in `answers`, or it is held to nothing."""
    assert {path.stem for path in FIXTURES.glob("*.json")} == set(answers)


@pytest.mark.parametrize("name", ["check", "floor", "menu", "item_gtc", "item_c5"])
def test_a_fixture_says_nothing_the_hub_does_not(name, answers):
    fixture = json.loads((FIXTURES / f"{name}.json").read_text(encoding="utf-8"))
    older = OLDER.get(name, {})
    found = strays(fixture, answers[name], BY_ID.get(name, frozenset()))
    wrong = [row for row in found if row.split(":", 1)[0] not in older]
    assert not wrong, (
        f"apps/pos_app/test/fixtures/{name}.json has what the hub does not answer:\n  "
        + "\n  ".join(wrong)
        + "\nThe app's tests pass against a hub that is not this one. Change the fixture (and the app's "
        "parsing) with the hub, or keep the old name in the hub's answer."
    )
    unused = set(older) - {row.split(":", 1)[0] for row in found}
    assert not unused, f"{name}: no longer older than the hub, take out of OLDER: {sorted(unused)}"


def test_the_check_says_what_it_is_for():
    hub = {"lines": [{"qty": 1, "seat": None, "modifiers": [{"label": "x"}]}], "status": {"T1": [{"total": "1.00"}]}}
    assert strays({"lines": [{"qty": 2, "seat": 3}]}, hub) == []  # fewer fields, a seat where the hub had none
    assert strays({"lines": [{"quantity": 2}]}, hub) == [".lines[].quantity: the hub gives no such field"]
    assert strays({"lines": [{"qty": "2"}]}, hub) == [".lines[].qty: string in the fixture, number from the hub"]
    assert strays({"lines": [{"modifiers": ["x"]}]}, hub) == [
        ".lines[].modifiers[]: string in the fixture, map from the hub"
    ]
    assert strays({"status": {"A7": [{"total": "9.00"}]}}, hub, {".status"}) == []
    assert strays({"status": {"A7": [{"due": "9.00"}]}}, hub, {".status"}) == [
        ".status.*[].due: the hub gives no such field"
    ]
