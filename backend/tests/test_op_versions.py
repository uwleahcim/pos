"""Each operation of the order log says which shape it is of (deep review of 2026-12-06, "Operations have no
schema version"; docs/op-versions.md).

A terminal can hold operations in its outbox for weeks, and a hub can be updated in between. `v` on an
operation says how its `data` is to be read; one that says nothing is of version 1, as every operation
written before this was. A hub reads an older operation through `UPGRADES`, each time, and never rewrites
the log; one newer than it reads it refuses (409 `newer_op`), and the screen keeps it.
"""

from __future__ import annotations

import re
from dataclasses import replace

import pytest
from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.sync import oplog
from pos.sync.oplog import OP_VERSION, UPGRADES, NewerOpError, OpStore, current

from .conftest import T0, make_op
from .hub.rig import REPO
from .orders.test_menu_orders import payload


def client() -> TestClient:
    return TestClient(create_app(OpStore(physical=lambda: T0 + 100)))


def test_an_operation_that_says_nothing_is_of_version_one():
    op = make_op("create", table="A1")
    assert op.v == 1 and current(op) is op
    c = client()
    assert c.post("/orders/o1/ops", json=[payload("a", "create", 0, table="A1")]).status_code == 202
    assert c.app.state.store.for_order("o1")[0].v == 1


def test_the_hub_keeps_the_version_a_screen_says_and_gives_it_back():
    c = client()
    sent = c.post("/orders/o1/ops", json=[{**payload("a", "create", 0, table="A1"), "v": OP_VERSION}])
    assert sent.status_code == 202 and sent.json()["accepted"] == ["a"]
    assert [op.v for op in c.app.state.store.for_order("o1")] == [OP_VERSION]


def test_an_operation_newer_than_the_hub_reads_is_refused_whole_and_the_screen_keeps_it():
    """409, not 422: the app sets aside for good what a 422 names, and holds and asks again after anything
    else (apps/pos_app/lib/outbox.dart). This is the second kind: the hub will take it once it is updated."""
    c = client()
    batch = [payload("a", "create", 0, table="A1"), {**payload("b", "set_field", 1, guests=2), "v": OP_VERSION + 1}]
    answer = c.post("/orders/o1/ops", json=batch)
    assert answer.status_code == 409
    detail = answer.json()["detail"]
    assert (detail["error"], detail["op_id"], detail["v"], detail["reads"]) == (
        "newer_op",
        "b",
        OP_VERSION + 1,
        OP_VERSION,
    )
    assert c.app.state.store.for_order("o1") == []  # nothing of the batch: the screen sends it all again


@pytest.mark.parametrize("v", [0, -1, "two", 1.5, None, 40_000])
def test_a_version_that_is_none_is_no_operation(v):
    answer = client().post("/orders/o1/ops", json=[{**payload("a", "create", 0), "v": v}])
    assert answer.status_code == 422


def test_the_store_itself_takes_nothing_newer_whoever_hands_it_over():
    """The hub's own writers (online orders, Shipday, the guest display) go past the API."""
    store = OpStore(physical=lambda: T0 + 100)
    newer = replace(make_op("create"), v=OP_VERSION + 1)
    with pytest.raises(NewerOpError):
        store.append([make_op("create", at=1), newer])
    assert len(store) == 0
    with pytest.raises(ValueError):
        store.append([replace(make_op("create"), v=0)])
    with pytest.raises(NewerOpError):
        oplog.replay([newer])


def test_an_older_operation_is_read_through_the_upgrades_and_stays_as_it_was_written(monkeypatch):
    """What the day version 2 arrives looks like: `guests` was called `covers` in version 1, say."""

    def covers_are_guests(op):
        data = dict(op.data)
        if "covers" in data:
            data["guests"] = data.pop("covers")
        return replace(op, data=data)

    monkeypatch.setattr(oplog, "OP_VERSION", 2)
    monkeypatch.setitem(UPGRADES, 1, covers_are_guests)
    old = make_op("create", at=0, covers=4)
    new = replace(make_op("set_field", at=1, table="B2"), v=2)
    store = OpStore(physical=lambda: T0 + 100)
    store.append([old, new])
    state = store.state("o1")
    assert (state.fields["guests"], state.fields["table"]) == (4, "B2")
    kept = store.for_order("o1")[0]
    assert (kept.v, kept.data) == (1, {"covers": 4})  # the log is not rewritten
    assert current(old).v == 2 and current(new) is new


def test_every_version_before_this_one_has_its_upgrade():
    """Raising `OP_VERSION` without saying how the version before is read would strand every older outbox."""
    assert sorted(UPGRADES) == list(range(1, OP_VERSION))


def test_the_app_writes_no_version_this_hub_does_not_read():
    """Hubs first, then the apps: the app of a commit stamps `opVersion` on what it rings in
    (`apps/pos_app/lib/outbox.dart`), and the hub of the same commit reads it. An app that went ahead would
    have every screen holding its orders back (409 `newer_op`) until the hubs caught up."""
    outbox = (REPO / "apps" / "pos_app" / "lib" / "outbox.dart").read_text()
    said = re.findall(r"^const opVersion = (\d+);$", outbox, re.M)
    assert len(said) == 1, "the app says once which version it writes: `const opVersion = N;` in lib/outbox.dart"
    assert 1 <= int(said[0]) <= OP_VERSION
    assert "'v': opVersion," in outbox, "and puts it on every operation it stamps"
