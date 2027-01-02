"""A percentage goes on a check once (docs/discounts.md, "Service charges").

A charge was judged by its name alone. Two screens that both put 18% on one check charged the table 36%, and
on the shift test of 2026-12-25 twenty of them put 50.00 of gratuity on a check of 13.90. One after the other
did the same as both at once, and nothing said so. A fixed amount may be meant more than once (corkage, by
the bottle).

Two screens in the same instant are judged one after the other: every batch with a charge is held to the lock
of `test_discounts_at_once.py`.
"""

from __future__ import annotations

import pytest
from fastapi.testclient import TestClient

from pos.orders.adjustments import PricingRules, default_rules

from ..conftest import managers_pin
from .test_adjustments import approval, client, payload, tea_and_duck

CATERING = {"code": "catering", "name": "Catering service", "kind": "percent", "value": "18"}
CORKAGE = {"code": "corkage", "name": "Corkage", "kind": "amount", "value": "15"}
_usual = default_rules().as_json()
BY_HAND = PricingRules.from_json({**_usual, "charges": [*_usual["charges"], CATERING, CORKAGE]})
"""A location with two charges staff put on, beside the automatic ones."""


@pytest.fixture
def c() -> TestClient:
    """Table o1 with a tea and half a duck there."""
    c = client(pricing=BY_HAND)
    tea_and_duck(c)
    return c


def put_on(c: TestClient, op_id: str, code: str, at: int, charge_id: str | None = None) -> dict:
    op = payload(op_id, "charge", at, charge_id=charge_id or f"C-{op_id}", code=code, applied_by="Amy")
    return c.post("/orders/o1/ops", json=[op]).json()


def charged(c: TestClient) -> list[tuple[str, str]]:
    return [(row["name"], row["amount"]) for row in c.get("/orders/o1/check").json()["charges"]]


def why(answer: dict) -> list[tuple[str, str, str, str]]:
    return [(r["op_id"], r["error"], r["problems"][0]["code"], r["problems"][0]["message"]) for r in answer["refused"]]


def test_a_percentage_goes_on_once_and_a_second_screen_is_told(c: TestClient):
    assert put_on(c, "d", "catering", 3)["accepted"] == ["d"]
    on = charged(c)
    assert [name for name, _ in on] == ["Catering service"]
    assert why(put_on(c, "e", "catering", 4)) == [
        ("e", "invalid_adjustment", "already_on", "Catering service is on this check already.")
    ]
    assert charged(c) == on
    # taken off, it goes on again
    off = payload("f", "remove_charge", 5, charge_id="C-d")
    assert c.post("/orders/o1/ops", json=[off]).json()["accepted"] == ["f"]
    assert put_on(c, "g", "catering", 6)["accepted"] == ["g"]
    assert charged(c) == on


def test_two_of_them_in_one_call_are_one(c: TestClient):
    """A screen back from an outage sends both taps together."""
    ops = [payload(f"d{n}", "charge", n, charge_id=f"C{n}", code="catering", applied_by="Amy") for n in (3, 4)]
    answer = c.post("/orders/o1/ops", json=ops).json()
    assert (answer["accepted"], [row[0] for row in why(answer)]) == (["d3"], ["d4"])
    assert len(charged(c)) == 1


def test_the_same_charge_sent_again_is_that_charge(c: TestClient):
    assert put_on(c, "d", "catering", 3, charge_id="C1")["accepted"] == ["d"]
    assert put_on(c, "e", "catering", 4, charge_id="C1")["accepted"] == ["e"]
    assert len(charged(c)) == 1


def test_a_fixed_amount_goes_on_as_often_as_it_is_put_on(c: TestClient):
    """Two bottles, two corkages."""
    assert put_on(c, "d", "corkage", 3)["accepted"] == ["d"]
    assert put_on(c, "e", "corkage", 4)["accepted"] == ["e"]
    assert charged(c) == [("Corkage", "15.00"), ("Corkage", "15.00")]


GRATUITY = "Gratuity 18% (party of 6 or more)"


def six_counted(c: TestClient, at: int) -> None:
    c.post("/orders/o1/ops", json=[payload("six", "set_field", at, guests=6)])


def test_the_gratuity_the_hub_put_on_is_not_put_on_again_by_hand(c: TestClient):
    six_counted(c, 3)
    on = charged(c)
    assert [name for name, _ in on] == [GRATUITY]
    assert why(put_on(c, "d", "auto_gratuity", 4)) == [
        ("d", "invalid_adjustment", "already_on", f"{GRATUITY} is on this check already.")
    ]
    assert charged(c) == on


def test_put_on_by_hand_for_a_small_party_it_does_not_come_a_second_time_when_six_are_counted(c: TestClient):
    """Nor once the check is closed, whose automatic charges the hub writes into the close."""
    assert put_on(c, "d", "auto_gratuity", 3)["accepted"] == ["d"]
    on = charged(c)
    six_counted(c, 4)
    assert charged(c) == on and len(on) == 1
    (own,) = [row for row in c.get("/orders/o1/check").json()["charge_table"] if row["charge_id"] == "auto_gratuity"]
    assert own["stands"] == "off"  # a screen with no hub adds none by itself either
    c.post("/orders/o1/ops", json=[payload("shut", "close", 5)])
    assert charged(c) == on
    # opened again and taken off, it is the hub's to put on for six
    again = payload("again", "reopen", 6, **managers_pin(c))
    c.post("/orders/o1/ops", json=[again, payload("off", "remove_charge", 7, charge_id="C-d")])
    assert charged(c) == on
    assert c.get("/orders/o1/check").json()["charges"][0]["automatic"] is True


def test_one_a_manager_took_off_can_be_put_on_again_once(c: TestClient):
    six_counted(c, 3)
    on = charged(c)
    off = payload("h", "remove_charge", 4, charge_id="auto_gratuity", approval=approval(c))
    assert c.post("/orders/o1/ops", json=[off]).json()["accepted"] == ["h"]
    assert charged(c) == []
    assert put_on(c, "i", "auto_gratuity", 5)["accepted"] == ["i"]
    assert [row[2] for row in why(put_on(c, "j", "auto_gratuity", 6))] == ["already_on"]
    assert charged(c) == on
