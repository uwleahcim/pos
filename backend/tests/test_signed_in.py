"""Who is acting is who signed in at the screen, not who the call says (docs/security.md, "Who is acting").

Signing in (PIN, tag, face, the time clock) gives the screen a token the hub signed. The screen sends it
with every call, and wherever a call is made in a person's name (the waitlist, reservations, texts, Shipday,
the turn for a table, notes, waste, who pays, the 86 list, a customer's note) the hub takes the person from
the token. The id or the name in the call is what screens older than the token still send: it decides
nothing, and without the token the call is refused, unless the hub was told to let older screens through
for the days of an upgrade (`POS_UNSIGNED_SCREENS=1`)."""

from __future__ import annotations

import logging
import re
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from pos.api import auth
from pos.api.app import create_app
from pos.api.auth import STAFF_SCOPE, STAFF_TTL
from pos.api.ops import signed_words
from pos.identity.staff import Staff
from pos.menu.fixtures.example import build_example
from pos.menu.service import MenuService
from pos.printing.service import PrintService
from pos.settings import SettingStore
from pos.sync.hlc import HLC
from pos.sync.oplog import OpStore
from pos.timeclock import clean_time_clock

from .conftest import T0, make_op, office

pytestmark = pytest.mark.as_sent  # every call here goes out as written: nothing signs it in for the test

AMY, BEN, MIKE, HOLLY = "s1", "s2", "s3", "s4"  # a server, a bartender, a manager, a host (the demo staff)
PINS = {AMY: "1111", BEN: "2222", MIKE: "9999", HOLLY: "3333"}


def hub() -> TestClient:
    settings = SettingStore()
    settings.put("time_clock", clean_time_clock({"enabled": True, "breaks_paid": False}))
    return TestClient(
        create_app(
            OpStore(physical=lambda: T0 + 100),
            menu=MenuService(build_example()),
            printing=PrintService([]),
            settings=settings,
        )
    )


def sign_in(c: TestClient, who: str) -> dict:
    answer = c.post("/signin", json={"device": "t1", "pin": PINS[who]})
    assert answer.status_code == 200, answer.text
    return answer.json()


def as_(c: TestClient, who: str) -> dict[str, str]:
    """The header a screen sends once that person signed in on it."""
    return {"authorization": f"Bearer {sign_in(c, who)['token']}"}


def refusal(answer) -> tuple[int, str]:
    return answer.status_code, answer.json()["detail"]["error"]


# --- the token ---------------------------------------------------------------------------------------------


def test_signing_in_gives_a_token_that_says_who_for_a_shift():
    c = hub()
    answer = sign_in(c, AMY)
    assert (answer["staff_id"], answer["name"], answer["role"], answer["method"]) == (AMY, "Amy", "server", "pin")
    grant = c.app.state.tokens.verify(answer["token"])
    assert (grant.staff_id, grant.name, grant.role, grant.scope) == (AMY, "Amy", "server", STAFF_SCOPE)
    assert answer["expires"] == grant.expires
    assert STAFF_TTL == 16 * 60 * 60


def test_the_time_clock_signs_in_with_a_token_too():
    c = hub()
    answer = c.post("/timeclock/punch", json={"device": "t1", "pin": PINS[BEN], "action": "state"})
    assert answer.status_code == 200, answer.text
    grant = c.app.state.tokens.verify(answer.json()["staff"]["token"])
    assert (grant.staff_id, grant.scope) == (BEN, STAFF_SCOPE)
    assert answer.json()["staff"]["expires"] == grant.expires


def test_a_sign_in_is_no_back_office_session_and_no_approval():
    c = hub()
    mike = as_(c, MIKE)  # a manager, signed in on the floor
    assert refusal(c.get("/reports/adjustments", headers=mike)) == (401, "sign_in")
    assert refusal(c.get("/admin/staff", headers=mike)) == (401, "sign_in")
    # and the back office's session is the person on the floor too: one PIN was typed for it
    office = c.post("/admin/session", json={"device": "t1", "pin": PINS[MIKE]}).json()["token"]
    party = {"staff_id": MIKE, "name": "Lin", "size": 2}
    made = c.post("/waitlist", json=party, headers={"authorization": f"Bearer {office}"})
    assert made.status_code == 200, made.text
    # a PIN typed for one void is neither
    approval = c.post("/approvals", json={"device": "t1", "pin": PINS[MIKE], "purpose": "void", "order_id": "o1"})
    held = {"authorization": f"Bearer {approval.json()['approval']}"}
    assert refusal(c.post("/waitlist", json=party, headers=held)) == (401, "signed_out")


# --- a call in a person's name ------------------------------------------------------------------------------

IN_A_NAME = [
    ("GET", "/notes", {"params": {"staff_id": AMY}}),
    ("POST", "/notes/seen", {"json": {"staff_id": AMY, "note_ids": []}}),
    ("GET", "/contests", {"params": {"staff_id": AMY}}),
    ("POST", "/waitlist", {"json": {"staff_id": AMY, "name": "Lin", "size": 2}}),
    ("PUT", "/waitlist/w1", {"json": {"staff_id": AMY, "name": "Lin", "size": 3}}),
    ("POST", "/waitlist/w1/called", {"json": {"staff_id": AMY, "on": True}}),
    ("POST", "/waitlist/w1/seat", {"json": {"staff_id": AMY, "table": "T1", "order_id": "o1"}}),
    ("POST", "/waitlist/w1/left", {"json": {"staff_id": AMY, "why": "left"}}),
    ("POST", "/waitlist/w1/back", {"json": {"staff_id": AMY}}),
    (
        "POST",
        "/reservations",
        {"json": {"staff_id": AMY, "name": "Lin", "size": 2, "day": "2026-12-01", "time": "18:00"}},
    ),
    (
        "PUT",
        "/reservations/b1",
        {"json": {"staff_id": AMY, "name": "Lin", "size": 2, "day": "2026-12-01", "time": "18:00"}},
    ),
    ("POST", "/reservations/b1/arrived", {"json": {"staff_id": AMY, "on": True}}),
    ("POST", "/reservations/b1/seat", {"json": {"staff_id": AMY, "table": "T1", "order_id": "o1"}}),
    ("POST", "/reservations/b1/cancel", {"json": {"staff_id": AMY, "why": "called"}}),
    ("POST", "/reservations/b1/back", {"json": {"staff_id": AMY}}),
    ("GET", "/texts", {"params": {"staff_id": AMY}}),
    ("GET", "/texts/unread", {"params": {"staff_id": AMY}}),
    ("GET", "/texts/with/7815550142", {"params": {"staff_id": AMY}}),
    ("POST", "/texts/with/7815550142", {"json": {"staff_id": AMY, "body": "Your table is ready"}}),
    ("POST", "/texts/with/7815550142/read", {"json": {"staff_id": AMY}}),
    ("GET", "/texts/picture/t1/0", {"params": {"staff_id": AMY}}),
    ("POST", "/shipday/orders/7/driver", {"json": {"staff_id": AMY, "driver_id": 3}}),
    ("POST", "/shipday/orders/7/driver/back", {"json": {"staff_id": AMY, "driver_id": 3}}),
    ("POST", "/shipday/orders/7/status", {"json": {"staff_id": AMY, "status": "STARTED", "was": "ACTIVE"}}),
    ("POST", "/shipday/orders/7/ready", {"json": {"staff_id": AMY}}),
    ("POST", "/shipday/send", {"json": {"staff_id": AMY, "order_id": "o1"}}),
    ("POST", "/floor/turn", {"json": {"staff_id": HOLLY, "server_id": AMY, "on": True}}),
    ("POST", "/orders/o1/payer", {"json": {"staff_id": AMY, "party": "w:w1", "pays": True}}),
    ("POST", "/waste", {"json": {"staff_id": AMY, "variant_id": "v1", "qty": 1, "reason": "dropped"}}),
    ("PUT", f"/staff/{AMY}/preferences", {"json": {"text_scale": 1.2}}),
    ("POST", "/menu/86", {"json": {"target_id": "v1", "status": "sold_out", "by": "Amy"}}),
    ("PUT", "/customers/7815550142", {"json": {"note": "Likes the window", "by": "Amy"}}),
    ("POST", "/online/seen", {"json": {"by": "Amy"}}),
]
"""Every call a screen makes in a person's name, as a screen sends it. Each names somebody on the staff."""


def named(call) -> str:
    return f"{call[0]} {call[1]}"


@pytest.mark.parametrize("call", IN_A_NAME, ids=named)
def test_without_a_sign_in_it_is_refused_whoever_it_names(call):
    method, path, sent = call
    c = hub()
    answer = c.request(method, path, **sent)
    assert refusal(answer) == (401, "signed_out"), answer.text
    assert answer.headers["x-pos-signed-out"] == "1"  # what the app locks its screen on
    assert "Sign in" in answer.json()["detail"]["message"]
    # and with a token nobody signed: the same
    forged = c.request(method, path, **sent, headers={"authorization": "Bearer made.up"})
    assert refusal(forged) == (401, "signed_out"), forged.text


@pytest.mark.parametrize("call", IN_A_NAME, ids=named)
def test_signed_in_the_call_is_heard(call):
    method, path, sent = call
    c = hub()
    answer = c.request(method, path, **sent, headers=as_(c, MIKE))
    assert answer.status_code != 401, answer.text
    assert "x-pos-signed-out" not in answer.headers


@pytest.mark.parametrize("call", IN_A_NAME, ids=named)
def test_a_hub_told_to_let_older_screens_through_takes_the_id_as_it_did(call, monkeypatch):
    monkeypatch.setenv("POS_UNSIGNED_SCREENS", "1")
    method, path, sent = call
    c = hub()
    assert c.request(method, path, **sent).status_code != 401
    # a screen that does sign in is still held to its token there
    forged = c.request(method, path, **sent, headers={"authorization": "Bearer made.up"})
    assert refusal(forged) == (401, "signed_out"), forged.text


def test_the_person_is_the_one_who_signed_in_not_the_one_the_call_names():
    c = hub()
    # Amy, a server, says she is Mike: the party is put down as hers
    made = c.post("/waitlist", json={"staff_id": MIKE, "name": "Lin", "size": 2}, headers=as_(c, AMY))
    assert made.status_code == 200, made.text
    assert [(p["name"], p["by"]) for p in made.json()["waiting"]] == [("Lin", "Amy")]
    # and says she is nobody the hub knows: she is still Amy
    made = c.post("/waitlist", json={"staff_id": "nobody", "name": "Okafor", "size": 4}, headers=as_(c, AMY))
    assert made.status_code == 200, made.text
    assert [(p["name"], p["by"]) for p in made.json()["waiting"]] == [("Lin", "Amy"), ("Okafor", "Amy")]


def test_a_server_cannot_borrow_the_hosts_id_to_say_who_is_in_the_turn():
    c = hub()
    word = {"staff_id": HOLLY, "server_id": AMY, "on": True}
    assert refusal(c.post("/floor/turn", json=word, headers=as_(c, AMY))) == (403, "not_allowed")
    assert c.post("/floor/turn", json=word, headers=as_(c, HOLLY)).status_code == 200


def test_the_kitchen_cannot_borrow_a_servers_id_to_read_the_customers_texts():
    c = hub()
    kitchen = c.app.state.tokens.issue("k1", "Kai", "kitchen", scope=STAFF_SCOPE)[0]
    c.app.state.tokens.still = None  # Kai is not on the demo staff: the token alone says who
    c.app.state.staff.use([*c.app.state.staff.all(), _person("k1", "Kai", "kitchen")])
    answer = c.get("/texts", params={"staff_id": AMY}, headers={"authorization": f"Bearer {kitchen}"})
    assert refusal(answer) == (403, "not_allowed")
    assert c.get("/texts", params={"staff_id": "k1"}, headers=as_(c, AMY)).status_code == 200


def _person(staff_id: str, name: str, role: str):
    from pos.identity.staff import Staff

    return Staff.with_pin(staff_id, name, role, "4321")


def test_what_a_person_sets_for_themselves_is_their_own():
    c = hub()
    amy = as_(c, AMY)
    assert refusal(c.put(f"/staff/{MIKE}/preferences", json={"text_scale": 1.3}, headers=amy)) == (403, "not_yours")
    assert c.put(f"/staff/{AMY}/preferences", json={"text_scale": 1.3}, headers=amy).status_code == 200
    assert c.get(f"/staff/{MIKE}/preferences").json()["preferences"]["text_scale"] == 1.0
    assert c.get(f"/staff/{AMY}/preferences").json()["preferences"]["text_scale"] == 1.3


def test_a_name_in_the_call_is_the_name_of_who_signed_in():
    c = hub()
    kept = c.put("/customers/7815550142", json={"note": "Likes the window", "by": "Mike"}, headers=as_(c, AMY))
    assert kept.status_code == 200, kept.text
    assert c.app.state.customers.get("7815550142")["by"] == "Amy"


def test_somebody_taken_off_the_staff_is_signed_out_at_once():
    c = hub()
    amy = as_(c, AMY)
    assert c.get("/notes", params={"staff_id": AMY}, headers=amy).status_code == 200
    c.app.state.staff.use([person for person in c.app.state.staff.all() if person.staff_id != AMY])
    assert refusal(c.get("/notes", params={"staff_id": AMY}, headers=amy)) == (401, "signed_out")


def test_a_token_runs_out_with_the_shift():
    c = hub()
    now = [1_800_000_000.0]
    c.app.state.tokens._clock = lambda: now[0]
    amy = as_(c, AMY)
    now[0] += STAFF_TTL - 60
    assert c.get("/notes", params={"staff_id": AMY}, headers=amy).status_code == 200
    now[0] += 120
    assert refusal(c.get("/notes", params={"staff_id": AMY}, headers=amy)) == (401, "signed_out")


# --- what stays as it was -----------------------------------------------------------------------------------


def test_an_order_is_taken_and_sent_with_nobody_signed_in():
    # what a screen rang while no hub answered arrives when one does, whoever is at the screen by then: an
    # order's steps carry who did them, and a step is never turned away for want of a sign-in
    c = hub()
    op = {
        "op_id": "a1",
        "order_id": "o1",
        "hlc": str(HLC(T0, 0, "t1")),
        "device": "t1",
        "kind": "create",
        "data": {"table": 1, "by": "Amy", "by_id": AMY},
    }
    assert c.post("/orders/o1/ops", json=[op]).status_code == 202
    assert c.get("/orders/o1").json()["status"] == "open"
    assert c.get("/orders", params={"hours": 24}).status_code == 200
    assert c.get("/menu").status_code == 200
    assert c.get("/staff").status_code == 200


# --- the hub's own terminal ---------------------------------------------------------------------------------

HUBCTL = Path(__file__).resolve().parents[2] / "infra" / "hub" / "hubctl"


def from_the_terminal() -> list[tuple[str, str]]:
    """Every call `hubctl` makes to the API, as it is written there: the method and the path (an order's
    number where the command takes one from whoever typed it)."""
    calls = set()
    for line in HUBCTL.read_text().splitlines():
        for path in re.findall(r"http://127\.0\.0\.1:8000(/[A-Za-z0-9_/$-]*)", line):
            calls.add(("POST" if re.search(r"-X POST\b", line) else "GET", re.sub(r"\$\w+", "301", path)))
    return sorted(calls)


def test_what_the_hubs_own_commands_call_is_answered_with_nobody_signed_in():
    """`hubctl` runs at the hub's terminal: nobody is signed in there, and no screen's token is at hand. A call
    of its that began to ask for a sign-in would break that command on every hub at its next update (it nearly
    did: "Ask now" and the copy of an online order are `hubctl online fetch` and `hubctl online show`)."""
    calls = from_the_terminal()
    assert {("POST", "/online/fetch"), ("GET", "/online/orders/301"), ("GET", "/health")} <= set(calls)
    assert len(calls) >= 10, calls
    c = hub()
    for method, path in calls:
        answer = c.request(method, path, json={} if method == "POST" else None)
        assert answer.status_code not in (401, 403), f"{method} {path}: {answer.text}"


# --- who did an order's operation ----------------------------------------------------------------------------


def op(kind: str, at: int, **data) -> dict:
    """An operation on check o1 as a screen sends it, stamped `at` ms after T0."""
    return {
        "op_id": f"op{at}",
        "order_id": "o1",
        "hlc": str(HLC(T0 + at, 0, "t1")),
        "device": "t1",
        "kind": kind,
        "data": data,
    }


def stored(c: TestClient, op_id: str) -> dict:
    """The operation's data as the hub wrote it down."""
    logged = c.get("/ops", params={"since": 0}, headers=office(c)).json()["ops"]
    return next(entry for entry in logged if entry["op_id"] == op_id)["data"]


def test_an_operation_is_written_down_under_whoever_signed_in_not_who_it_names():
    c = hub()
    # Amy, a server, rings a check and says Mike did: it is Amy's
    sent = [
        op("create", 1, order_type="takeout", by="Mike", by_id=MIKE),
        op("allergy", 2, note="nuts", by="Mike", by_id=MIKE),
    ]
    answer = c.post("/orders/o1/ops", json=sent, headers=as_(c, AMY))
    assert answer.status_code == 202, answer.text
    assert (stored(c, "op1")["by"], stored(c, "op1")["by_id"]) == ("Amy", AMY)
    assert (stored(c, "op2")["by"], stored(c, "op2")["by_id"]) == ("Amy", AMY)


def test_an_operation_that_names_nobody_gets_the_sign_in_where_its_kind_takes_a_name():
    c = hub()
    sent = [op("create", 1, order_type="takeout"), op("allergy", 2, note="shellfish")]
    assert c.post("/orders/o1/ops", json=sent, headers=as_(c, BEN)).status_code == 202
    assert "by" not in stored(c, "op1")  # a `create` says nothing of who, unless the screen did
    assert (stored(c, "op2")["by"], stored(c, "op2")["by_id"]) == ("Ben", BEN)


def test_an_operation_stamped_while_no_backend_answered_keeps_the_screens_word():
    c = hub()
    # rung by Ben with the hubs gone (ADR 6), sent when the outbox drained with Amy signed in
    sent = [op("create", 1, order_type="takeout", by="Ben", by_id=BEN, offline=True)]
    assert c.post("/orders/o1/ops", json=sent, headers=as_(c, AMY)).status_code == 202
    assert (stored(c, "op1")["by"], stored(c, "op1")["by_id"], stored(c, "op1")["offline"]) == ("Ben", BEN, True)


def test_a_discount_says_who_put_it_on_from_the_sign_in_and_nothing_else_of_it_changes():
    amy = Staff.with_pin(AMY, "Amy", "server", "1111")
    given = make_op("discount", at=5, discount_id="d1", applied_by="Mike")
    [stamped] = signed_words([given], amy)
    assert stamped.data == {**given.data, "applied_by": "Amy"}
    bare = make_op("discount", at=6, discount_id="d2")
    assert signed_words([bare], amy) == [bare]
    # every kind that names its doer is stamped, named or not; one that does not is left as it came
    assert signed_words([make_op("pay", at=7, payment_id="p1")], amy)[0].data["by_id"] == AMY
    fire = make_op("fire", at=8, course="*")
    assert signed_words([fire], amy) == [fire]


def test_with_no_sign_in_an_operation_is_taken_as_it_came_and_the_log_says_so(caplog, monkeypatch):
    from pos.api import ops as ops_module

    monkeypatch.setattr(ops_module, "_unsigned_said", {})
    c = hub()
    sent = [op("create", 1, order_type="takeout", by="Mike", by_id=MIKE)]
    with caplog.at_level(logging.WARNING, logger="pos.api.ops"):
        assert c.post("/orders/o1/ops", json=sent).status_code == 202
        # a kitchen screen's word that names nobody is nothing to say
        assert c.post("/orders/o1/ops", json=[op("done", 2, station="wok", line_ids=[])]).status_code == 202
    assert (stored(c, "op1")["by"], stored(c, "op1")["by_id"]) == ("Mike", MIKE)
    said = [r.getMessage() for r in caplog.records if "no sign-in" in r.getMessage()]
    assert len(said) == 1 and "screen t1" in said[0] and "Mike's name" in said[0]


def test_a_forged_sign_in_on_an_orders_operations_is_refused():
    c = hub()
    forged = c.post(
        "/orders/o1/ops", json=[op("create", 1, order_type="takeout")], headers={"authorization": "Bearer made.up"}
    )
    assert refusal(forged) == (401, "signed_out")


# --- the line that lets older screens through runs out ----------------------------------------------------------

T_SET = 1_800_000_000.0
DAY = 86400.0


def line_in(monkeypatch, tmp_path: Path, since: float) -> list[float]:
    """The hub's file with the line in it, its keys folder in `tmp_path`, and its clock at `since`: the list
    holds the clock, for a test to move."""
    monkeypatch.setenv("POS_UNSIGNED_SCREENS", "1")
    monkeypatch.setenv("POS_KEYS_FILE", str(tmp_path / "vault.key"))
    monkeypatch.setattr(auth, "_unsigned", {})
    monkeypatch.setattr(auth, "_warned", {})
    clock = [since]
    monkeypatch.setattr(auth, "_clock", lambda: clock[0])
    return clock


def test_the_line_holds_a_week_from_when_the_hub_first_saw_it_and_no_longer(monkeypatch, tmp_path):
    clock = line_in(monkeypatch, tmp_path, T_SET)
    assert auth.unsigned_screens() is True
    assert (tmp_path / "unsigned-since").read_text().strip() == "1800000000"
    clock[0] = T_SET + 6 * DAY
    assert auth.unsigned_screens() is True
    # the hub restarts on the sixth day: the file says when the week began, not the restart
    monkeypatch.setattr(auth, "_unsigned", {})
    assert auth.unsigned_screens() is True
    clock[0] = T_SET + 7 * DAY + 1
    assert auth.unsigned_screens() is False


def test_after_the_week_the_calls_are_refused_as_without_the_line_and_the_log_says_why(monkeypatch, tmp_path, caplog):
    clock = line_in(monkeypatch, tmp_path, T_SET)
    c = hub()
    party = {"staff_id": MIKE, "name": "Lin", "size": 2}
    assert c.post("/waitlist", json=party).status_code == 200
    clock[0] = T_SET + 8 * DAY
    with caplog.at_level(logging.WARNING, logger="pos.api.auth"):
        refused = c.post("/waitlist", json={**party, "name": "Okafor"})
    assert refusal(refused) == (401, "signed_out")
    said = [r.getMessage() for r in caplog.records if "no longer holds" in r.getMessage()]
    assert len(said) == 1 and "8 days" in said[0]
    # a screen that does sign in is heard, as ever
    assert c.post("/waitlist", json={**party, "name": "Okafor"}, headers=as_(c, AMY)).status_code == 200


def test_the_line_taken_out_forgets_when_the_week_began(monkeypatch, tmp_path):
    clock = line_in(monkeypatch, tmp_path, T_SET)
    assert auth.unsigned_screens() is True
    # the line is taken out and the hub restarted (hubctl update): the file goes with it
    monkeypatch.delenv("POS_UNSIGNED_SCREENS")
    monkeypatch.setattr(auth, "_unsigned", {})
    clock[0] = T_SET + 30 * DAY
    assert auth.unsigned_screens() is False
    assert not (tmp_path / "unsigned-since").exists()
    # a change-over a month later has a week of its own
    monkeypatch.setenv("POS_UNSIGNED_SCREENS", "1")
    monkeypatch.setattr(auth, "_unsigned", {})
    assert auth.unsigned_screens() is True
    clock[0] = T_SET + 36 * DAY
    assert auth.unsigned_screens() is True


def test_where_there_is_no_folder_to_remember_in_the_process_s_start_is_when(monkeypatch):
    monkeypatch.setenv("POS_UNSIGNED_SCREENS", "1")
    monkeypatch.setenv("POS_KEYS_FILE", "/nowhere/at/all/vault.key")
    monkeypatch.setattr(auth, "_unsigned", {})
    monkeypatch.setattr(auth, "_warned", {})
    assert auth.unsigned_screens(now=T_SET) is True
    assert auth.unsigned_screens(now=T_SET + 2 * DAY) is True  # the file is looked for again, and is not there
    assert auth.unsigned_screens(now=T_SET + 8 * DAY) is False
