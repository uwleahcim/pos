"""The text that tells a waiting party its table is ready (`pos.api.party_texts`, docs/waitlist.md, "A text
when the table is ready"): one tap of a host's sends it, for a few seconds it can be taken back, and the list
says what became of it and what the guest answered. Nothing of it is written on the party: it is read from
the conversation under the number the party left. Twilio is stood in for, as in tests/test_text_inbox.py;
nothing here reaches the internet, and the numbers are made up."""

from __future__ import annotations

import logging
from datetime import UTC, datetime
from email.utils import format_datetime
from typing import Any

import httpx
import psycopg
import pytest
from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.api.party_texts import HELD, OFFERED, as_called
from pos.identity.staff import Directory, Staff
from pos.menu.service import MenuService, load_definitions
from pos.messaging import table_text
from pos.printing.service import PrintService
from pos.sync.oplog import OpStore
from pos.texts import RECEIVED, RESTARTED, ReadOnlyError, Text, Texts, TextStore
from pos.texts_pg import PgTextStore
from pos.twilio import TwilioConfig, TwilioMessenger
from pos.waitlist import PgWaitStore, Waitlist, WaitStore

from . import both
from .conftest import office
from .test_door_at_once import in_between
from .test_text_inbox import ACCOUNT, FROM, LEE, PAT, TOKEN, FakeTwilio, sid
from .test_waitlist import MINUTE, Wall, at

kept_in = both.versions(
    "waitlist_party",
    "text_message",
    "text_thread",
    "text_picture",
    hubs={"default_text_store": (TextStore, PgTextStore), "default_wait_store": (WaitStore, PgWaitStore)},
)
"""Every test here is run on both versions of both stores (tests/both.py)."""

HOLLY, KEN = {"staff_id": "s4"}, {"staff_id": "s5"}
READY = "Hi Chen, your table at China Sky is ready. Please see the host. Need a few more minutes? Reply to this text."
STOP_LINE = "\nReply STOP to opt out."
A, B, C = "a" * 32, "b" * 32, "c" * 32  # what a screen calls a text: 32 digits and letters a to f


class Phones(FakeTwilio):
    """Twilio, and the phones behind it: it can also refuse a text (`refuses`, its own error number), and say
    of one it took that it did not arrive (`undelivered`)."""

    def __init__(self) -> None:
        super().__init__()
        self.refuses: int | None = None
        self.undelivered: int | None = None

    def __call__(self, request: httpx.Request) -> httpx.Response:
        if request.method == "POST" and self.refuses is not None and not self.down:
            return httpx.Response(400, json={"code": self.refuses})
        one = request.method == "GET" and "/Messages/" in request.url.path and "/Media" not in request.url.path
        if one and self.undelivered is not None:
            return httpx.Response(200, json={"status": "undelivered", "error_code": self.undelivered})
        return super().__call__(request)


class Door:
    """The host's stand of a restaurant with a Twilio account, at six in the evening: the clock is moved by
    hand, a text goes when its time has come (`passes`) and a guest's is heard when Twilio is asked."""

    def __init__(self, *, twilio: bool = True, location: str | None = "China Sky") -> None:
        self.wall = Wall(at(18))
        self.phones = Phones()
        self.messenger = TwilioMessenger(
            TwilioConfig(ACCOUNT, TOKEN, FROM),
            transport=self.phones.transport,
            now=lambda: self.wall.now / 1000,
            ticks=lambda: self.wall.now / 1000,
            background=False,
        )
        staff = [("s1", "Amy", "server"), ("s3", "Mike", "manager"), ("s4", "Holly", "host"), ("s5", "Ken", "kitchen")]
        pins = {"s1": "1111", "s3": "9999", "s4": "3333", "s5": "5555"}
        more = {"messenger": self.messenger} if twilio else {}
        self.app = create_app(
            OpStore(physical=self.wall),
            staff=Directory([Staff.with_pin(key, name, role, pins[key]) for key, name, role in staff]),
            menu=MenuService(load_definitions("restaurant")),
            printing=PrintService([]),
            waitlist=Waitlist(both.store(WaitStore, PgWaitStore, lent=True), now_ms=self.wall),
            location=location,
            **more,
        )
        self.c = TestClient(self.app)
        self.texts: Texts = self.app.state.texts
        self.written = 0

    def passes(self, seconds: float) -> None:
        """Time goes by, and the line of texts works what is due."""
        self.wall.now += int(seconds * 1000)
        self.messenger.run_due()

    def arrives(self) -> None:
        """The text goes, and Twilio is asked a few seconds on what became of it."""
        self.passes(HELD)
        self.passes(8)

    def add(self, name: str = "Chen", size: int = 4, phone: str = "781 555 0142", **more: Any) -> str:
        r = self.c.post("/waitlist", json={**HOLLY, "name": name, "size": size, "phone": phone, **more})
        assert r.status_code == 200, r.text
        return str(r.json()["party"]["id"])

    def tap(self, party: str, text_id: str | None = None, *, by: dict[str, str] = HOLLY, **more: Any) -> dict[str, Any]:
        r = self.post(party, by=by, id=text_id, **more)
        assert r.status_code == 200, r.text
        told: dict[str, Any] = r.json()
        return told

    def post(self, party: str, *, by: dict[str, str] = HOLLY, **body: Any) -> httpx.Response:
        return self.c.post(f"/waitlist/{party}/text", json={**by, **body})

    def undo(self, party: str, text_id: str | None) -> httpx.Response:
        return self.post(party, on=False, id=text_id)

    def says(self, party: str, by: dict[str, str] | None = HOLLY) -> Any:
        """What the list says of the party's text, to whoever reads it."""
        told = self.c.get("/waitlist", params=by or {}).json()
        return next(row["text"] for row in told["waiting"] if row["id"] == party)

    def state(self, party: str) -> str:
        return str(self.says(party)["state"])

    def writes(self, body: str, who: str = PAT) -> None:
        """A guest texts the restaurant, and the hub hears of it."""
        self.written += 1
        self.phones.add(
            {
                "sid": sid(self.written),
                "direction": "inbound",
                "from": who,
                "to": FROM,
                "body": body,
                "status": "received",
                "num_media": "0",
                "date_sent": format_datetime(datetime.fromtimestamp(self.wall.now / 1000, UTC)),
                "error_code": None,
            }
        )
        self.app.state.text_listener.round()

    def opens(self, who: str = PAT) -> dict[str, Any]:
        """Somebody opens the conversation, and what is in it."""
        self.c.post(f"/texts/with/{who}/read", json=HOLLY)
        told: dict[str, Any] = self.c.get(f"/texts/with/{who}", params=HOLLY).json()
        return told

    def told_ms(self) -> dict[str, int | None]:
        """When each party tonight was told that its table is ready, as the suggested wait counts it."""
        waitlist = self.app.state.waitlist
        return {party.party_id: party.called_ms for party in as_called(self.app.state, waitlist.store.since(0))}

    def sent(self) -> list[tuple[str, str]]:
        return [(post["To"], post["Body"]) for post in self.phones.posts]


def refused(r: httpx.Response) -> tuple[int, str, str]:
    return r.status_code, r.json()["detail"]["error"], r.json()["detail"].get("message", "")


NOTHING = {"can": True, "stopped": False, "state": "", "at_ms": None, "said": "", "wrote": None, "unread": 0}


# --- one tap -------------------------------------------------------------------------------------------------


def test_one_tap_texts_the_party_and_the_list_says_what_became_of_it():
    door = Door()
    chen = door.add()
    assert door.says(chen) == NOTHING
    door.passes(600)
    told = door.tap(chen, A)
    # the answer has the words the guest will read, and for how long they can be taken back
    assert told["held"] == {"id": A, "words": READY + STOP_LINE, "seconds": OFFERED}
    waits = {**NOTHING, "state": "waiting", "at_ms": door.wall.now}
    assert told["party"]["text"] == told["waiting"][0]["text"] == door.says(chen) == waits
    door.passes(HELD - 0.1)
    assert door.sent() == [], "it is held for a few seconds"
    door.passes(0.1)
    assert door.sent() == [(PAT, READY + STOP_LINE)]
    assert door.says(chen) == {**waits, "state": "sent"}
    door.passes(8)  # Twilio is asked what became of it
    assert door.says(chen) == {**waits, "state": "delivered"}
    # a text is no call by voice: that mark is the host's to set
    assert told["party"]["called_ms"] is None


def test_the_text_is_in_the_guest_s_conversation_under_the_party_s_name():
    door = Door()
    door.tap(door.add(), A)
    door.passes(HELD)
    told = door.opens()
    (text,) = told["texts"]
    assert (text["id"], text["kind"], text["by"], text["order_id"]) == (A, "table", "Holly", "")
    assert (told["thread"]["name"], told["thread"]["last"]["kind"]) == ("Chen", "table")
    listed = door.c.get("/texts", params=HOLLY).json()
    assert (listed["unread"], [thread["name"] for thread in listed["threads"]]) == (0, ["Chen"])


def test_how_to_stop_is_said_in_the_first_text_to_a_number_alone():
    door = Door()
    chen = door.add()
    door.tap(chen, A)
    door.passes(HELD)
    assert door.tap(chen, B, again=True)["held"]["words"] == READY
    door.passes(HELD)
    assert door.sent() == [(PAT, READY + STOP_LINE), (PAT, READY)]
    # nor to a guest who texted the restaurant before, and the name is never said twice
    door.writes("Is the patio open?", who=LEE)
    assert door.tap(door.add("Lee", phone="781-555-0177"), C)["held"]["words"] == READY.replace("Chen", "Lee")


@pytest.mark.parametrize(
    ("name", "location", "words"),
    [
        ("Chen", "China Sky", READY),
        ("  Wei  Chen ", "China Sky", READY.replace("Hi Chen", "Hi Wei Chen")),
        ("陈", "China Sky", READY.replace("Chen", "陈")),
        ("{name}", "China Sky", READY.replace("Chen", "{name}")),
        ("", "China Sky", READY.replace("Chen", "there")),
        ("Chen", "", READY.replace(" at China Sky", "")),
    ],
)
def test_the_words_name_the_guest_and_the_restaurant(name, location, words):
    assert table_text(name, location=location) == words
    assert "cancel" not in words.lower(), "the phone companies take that answer for STOP"


def test_a_restaurant_the_hub_has_no_name_for_is_not_named():
    door = Door(location=None)
    words = door.tap(door.add(), A)["held"]["words"]
    assert words == READY.replace(" at China Sky", "") + STOP_LINE


# --- taken back ----------------------------------------------------------------------------------------------


def test_a_tap_by_mistake_is_taken_back_and_nothing_is_left_of_it():
    door = Door()
    chen = door.add()
    door.tap(chen, A)
    door.passes(HELD - 1)
    told = door.undo(chen, A)
    assert told.status_code == 200 and told.json()["held"] is None
    assert told.json()["party"]["text"] == door.says(chen) == NOTHING
    door.passes(3600)
    assert door.sent() == []
    assert door.c.get("/texts", params=HOLLY).json()["threads"] == []
    assert door.messenger.about()["day"] == {"texts": 0, "delivered": 0, "failed": 0}
    # asked again, as a screen does that heard no answer, it says the same
    assert door.undo(chen, A).json()["party"]["text"] == NOTHING
    # and the next one is the first text to the number again
    assert door.tap(chen, B)["held"]["words"] == READY + STOP_LINE


def test_a_text_that_went_is_not_taken_back():
    door = Door()
    chen = door.add()
    door.tap(chen, A)
    door.passes(HELD)
    assert refused(door.undo(chen, A)) == (409, "already_sent", "The text has gone already.")
    assert door.state(chen) == "sent" and len(door.opens()["texts"]) == 1
    door.passes(8)
    assert refused(door.undo(chen, A))[:2] == (409, "already_sent") and door.state(chen) == "delivered"


def test_taking_back_names_its_text_and_leaves_the_one_before():
    door = Door()
    chen = door.add()
    door.tap(chen, A)
    door.arrives()
    first = door.says(chen)
    door.passes(600)
    door.tap(chen, B, again=True)
    assert door.state(chen) == "waiting"
    assert door.undo(chen, B).status_code == 200 and door.says(chen) == first
    assert door.undo(chen, B).status_code == 200, "the second is gone from here, and the first is not meant"
    assert refused(door.undo(chen, A))[:2] == (409, "already_sent")
    # without a name it is the newest one of the party's
    door.tap(chen, again=True)
    assert door.undo(chen, None).status_code == 200 and door.says(chen) == first
    assert refused(door.undo(chen, None))[:2] == (409, "already_sent")
    assert door.undo(door.add("Diaz", phone=""), None).status_code == 200  # nothing was sent: nothing to do


def test_only_a_text_of_this_kind_is_taken_back_this_way():
    door = Door()
    chen = door.add()
    typed = {**HOLLY, "body": "Your table is almost ready", "id": A}
    assert door.c.post(f"/texts/with/{PAT}", json=typed).status_code == 200
    assert door.undo(chen, A).status_code == 200  # as one that is not there
    door.passes(0)
    assert door.sent() == [(PAT, "China Sky: Your table is almost ready" + STOP_LINE)]


def test_a_text_that_waits_for_its_next_try_can_still_be_taken_back():
    door = Door()
    chen = door.add()
    door.tap(chen, A)
    door.phones.down = True
    door.passes(HELD)  # Twilio is not reached: it waits for its next try
    assert door.state(chen) == "waiting"
    assert door.undo(chen, A).status_code == 200 and door.says(chen) == NOTHING
    door.phones.down = False
    door.passes(60)
    assert door.sent() == []


# --- once ----------------------------------------------------------------------------------------------------


def test_a_party_is_texted_once_however_often_it_is_tapped():
    door = Door()
    chen = door.add()
    door.tap(chen, A)
    # the same tap sent again, and another host's
    held = {"id": A, "words": READY + STOP_LINE, "seconds": OFFERED}
    assert door.tap(chen, A)["held"] == door.tap(chen, B, by={"staff_id": "s1"})["held"] == held
    door.passes(HELD)
    told = door.tap(chen, C)
    assert told["held"] is None and told["party"]["text"]["state"] == "sent"
    door.passes(8)
    assert door.tap(chen, A)["held"] is None and door.state(chen) == "delivered"
    assert len(door.sent()) == 1 and [text["id"] for text in door.opens()["texts"]] == [A]


def test_a_later_tap_is_offered_what_is_left_of_the_time():
    door = Door()
    chen = door.add()
    door.tap(chen, A)
    offered = []
    for _ in range(6):
        door.passes(1)
        held = door.tap(chen, B, by={"staff_id": "s1"})["held"]
        offered.append(held and held["seconds"])
    # what is offered can still be done: the text goes two seconds after the last of it
    assert offered == [OFFERED - 1, OFFERED - 2, OFFERED - 3, OFFERED - 4, None, None]
    assert door.sent() == [] and door.state(chen) == "waiting"


def test_a_second_text_goes_when_it_is_asked_for_and_then_once_too():
    door = Door()
    chen = door.add()
    first = door.tap(chen, A)["party"]["text"]["at_ms"]
    door.arrives()
    door.passes(300)
    again = door.tap(chen, B, again=True)
    assert again["held"]["id"] == B and again["party"]["text"]["at_ms"] == door.wall.now
    assert door.tap(chen, B, again=True)["held"]["id"] == B
    door.passes(HELD)
    assert len(door.sent()) == 2 and door.state(chen) == "sent"
    # they were told when the first one went, for the wait that is suggested to the next party
    assert door.told_ms() == {chen: first}


def test_two_hosts_tapping_in_the_same_moment_send_one_text():
    """The second tap comes when the first has read that nobody texted the party, and has not written yet."""
    door = Door()
    chen = door.add()
    waitlist = door.app.state.waitlist
    other = in_between(waitlist, lambda: door.tap(chen, B, by={"staff_id": "s1"}), store=door.texts.store, name="since")
    first = door.tap(chen, A)
    other["joined"]()
    assert first["held"] is not None and other["second"]["held"] == first["held"]
    door.passes(HELD)
    assert len(door.sent()) == 1


def test_a_text_that_did_not_go_says_why_and_the_next_tap_sends_another():
    door = Door()
    chen = door.add()
    door.phones.refuses = 21614
    door.tap(chen, A)
    door.passes(HELD)
    said = "that number is no mobile number (Twilio's error 21614)"
    assert (door.state(chen), door.says(chen)["said"]) == ("failed", said)
    assert door.undo(chen, A).status_code == 200, "nothing went: there is nothing to take back"
    assert door.state(chen) == "failed"
    door.phones.refuses = None
    assert door.tap(chen, B)["held"]["id"] == B
    door.passes(HELD)
    assert door.state(chen) == "sent" and door.says(chen)["said"] == ""
    # one Twilio took and the phone company did not deliver says so a few seconds on
    door.phones.undelivered = 30006
    door.passes(8)
    assert (door.state(chen), "landline" in door.says(chen)["said"]) == ("failed", True)


def test_a_hub_that_stops_with_a_text_in_hand_does_not_send_it_later():
    door = Door()
    chen = door.add()
    door.tap(chen, A)
    door.messenger.close()
    assert (door.state(chen), door.says(chen)["said"]) == ("failed", RESTARTED) and door.sent() == []


def test_past_the_hour_s_limit_the_answer_says_that_it_did_not_go(monkeypatch):
    monkeypatch.setattr("pos.twilio.MOST_AN_HOUR", 1)
    door = Door()
    door.tap(door.add("Lee", phone="781-555-0177"), A)
    told = door.tap(door.add(), B)
    assert told["held"] is None and told["party"]["text"]["state"] == "failed"


# --- who is not texted ---------------------------------------------------------------------------------------


def test_a_party_with_no_number_a_text_can_go_to_says_nothing_of_texts():
    door = Door()
    for phone in ("", "555 0142"):  # none, and one without its area code
        party = door.add("Diaz", phone=phone)
        assert door.says(party) is None
        assert refused(door.post(party)) == (422, "no_number", "Diaz left no number a text can go to.")
    assert door.sent() == []


def test_a_hub_without_a_twilio_account_says_so():
    door = Door(twilio=False)
    chen = door.add()
    assert door.says(chen) is None
    status, error, message = refused(door.post(chen))
    assert (status, error) == (409, "no_service") and "Keys and connections" in message
    assert door.undo(chen, None).status_code == 200


def test_a_guest_who_answered_stop_is_not_texted():
    door = Door()
    chen = door.add()
    door.writes("STOP")
    assert door.says(chen)["stopped"] is True and door.says(chen)["state"] == ""
    assert door.says(chen, KEN) == {**NOTHING, "can": False}, "what the guest answered is for who may read texts"
    assert refused(door.post(chen))[:2] == (409, "stopped") and door.sent() == []
    door.writes("START")
    assert door.says(chen)["stopped"] is False and door.post(chen).status_code == 200


def test_a_party_that_is_off_the_list_is_not_texted_and_says_nothing_of_texts():
    door = Door()
    chen = door.add()
    door.tap(chen, A)
    door.passes(HELD)
    told = door.c.post(f"/waitlist/{chen}/left", json=HOLLY).json()
    assert "text" not in told["party"] and "text" not in told["earlier"][0]
    assert refused(door.post(chen)) == (409, "not_waiting", "Chen is off the list. Put them back first.")
    assert refused(door.post("0" * 32))[:2] == (404, "unknown_party")
    # put back, it says again what it was texted
    back = door.c.post(f"/waitlist/{chen}/back", json=HOLLY).json()
    assert back["party"]["text"]["state"] == "sent"


@pytest.mark.parametrize(
    ("way", "body", "status"), [("seat", {"table": "A1"}, "seated"), ("left", {"why": "no_show"}, "left")]
)
def test_undo_spares_a_party_that_went_off_the_list_meanwhile_too(way, body, status):
    door = Door()
    chen = door.add()
    door.tap(chen, A)
    assert door.c.post(f"/waitlist/{chen}/{way}", json={**HOLLY, **body}).status_code == 200
    r = door.undo(chen, A)
    assert r.status_code == 200 and r.json()["party"]["status"] == status
    door.passes(HELD)
    assert door.sent() == [] and door.opens()["texts"] == []


def test_a_party_that_is_seated_at_once_is_texted_all_the_same():
    """A host may mark the table as theirs first, and text them in to it."""
    door = Door()
    chen = door.add()
    door.tap(chen, A)
    door.c.post(f"/waitlist/{chen}/seat", json={**HOLLY, "table": "A1"})
    door.passes(HELD)
    assert len(door.sent()) == 1


def test_only_who_may_text_sends_one_and_reads_what_a_guest_wrote():
    door = Door()
    chen = door.add()
    door.tap(chen, A)
    door.passes(HELD)
    door.writes("Parking now")
    r = door.post(chen, by=KEN)
    assert (r.status_code, r.json()["detail"]) == (403, {"error": "not_allowed", "role": "kitchen", "power": "texts"})
    assert door.post(chen, by=KEN, on=False).status_code == 403
    assert door.says(chen)["wrote"]["body"] == "Parking now"
    # that the party was texted is no secret of the floor's; what the guest answered is for who may read texts
    sent = {**NOTHING, "can": False, "state": "sent", "at_ms": door.says(chen)["at_ms"]}
    assert door.says(chen, KEN) == sent
    assert door.says(chen, None) == sent, "nobody signed in"
    ran_out = {"authorization": "Bearer none-of-the-hub-s"}
    told = door.c.get("/waitlist", headers=ran_out)
    assert told.status_code == 200 and told.json()["waiting"][0]["text"] == sent
    # the table of who may do what is the location's own
    put = door.c.put("/settings/powers", json={"roles": {"texts": ["server"]}}, headers=office(door.c))
    assert put.status_code == 200
    assert door.says(chen) == sent and door.post(chen).status_code == 403
    assert door.says(chen, {"staff_id": "s1"})["can"] is True


def test_what_a_screen_calls_a_text_is_shaped_like_the_hub_s_own_names():
    door = Door()
    assert door.post(door.add(), id="../texts").status_code == 422


# --- what the guest answers ----------------------------------------------------------------------------------


def test_what_the_guest_answers_is_on_the_list_until_it_is_read_and_after():
    door = Door()
    chen = door.add()
    door.tap(chen, A)
    door.passes(HELD + 30)
    door.writes("Parking now")
    door.passes(5)
    door.writes("5 more minutes please")
    says = door.says(chen)
    assert (says["wrote"]["body"], says["wrote"]["inbound"], says["unread"]) == ("5 more minutes please", True, 2)
    door.opens()
    says = door.says(chen)
    assert (says["wrote"]["body"], says["unread"]) == ("5 more minutes please", 0), "read, and it still counts"
    # an answer by hand changes nothing of that, and is not taken for the text that the table is ready
    at_ms = says["at_ms"]
    assert door.c.post(f"/texts/with/{PAT}", json={**HOLLY, "body": "No rush"}).status_code == 200
    assert door.says(chen)["at_ms"] == at_ms and door.says(chen)["wrote"]["body"] == "5 more minutes please"
    # texted again, what the guest wrote before it is answered
    door.passes(300)
    door.tap(chen, B, again=True)
    assert door.says(chen)["wrote"] is None


def test_a_guest_who_writes_before_being_texted_is_heard_too():
    door = Door()
    door.writes("Do you have high chairs?")  # before they came: the page Texts says it, the list does not
    door.passes(600)
    chen = door.add()
    assert door.says(chen) == NOTHING
    door.passes(60)
    door.writes("We are outside")
    says = door.says(chen)
    assert (says["state"], says["wrote"]["body"], says["unread"]) == ("", "We are outside", 1)
    # a tap texts them, and nobody has read what they wrote by it
    door.tap(chen, A)
    says = door.says(chen)
    assert (says["state"], says["wrote"]["body"], says["unread"]) == ("waiting", "We are outside", 1)
    assert door.c.get("/texts/unread", params=HOLLY).json()["unread"] == 1
    door.undo(chen, A)
    door.opens()
    says = door.says(chen)
    assert (says["state"], says["wrote"]["body"], says["unread"]) == ("", "We are outside", 0)
    # once it was read and the party was texted after it, it is an old matter
    door.passes(60)
    door.tap(chen, B)
    assert door.says(chen)["wrote"] is None


def test_a_number_that_is_put_right_reads_as_not_texted():
    door = Door()
    chen = door.add(phone="781 555 0177")
    door.tap(chen, A)
    door.passes(HELD)
    body = {**HOLLY, "name": "Chen", "size": 4, "phone": "(781) 555-0142"}
    assert door.c.put(f"/waitlist/{chen}", json=body).json()["party"]["text"] == NOTHING
    door.tap(chen, B)
    door.passes(HELD)
    assert [to for to, _ in door.sent()] == [LEE, PAT]


def test_a_guest_who_comes_a_second_time_in_one_evening_begins_anew():
    door = Door()
    lee = door.add("Lee", phone="781 555 0177")  # waits all along: the texts are read from when they came
    chen = door.add()
    door.tap(chen, A)
    door.passes(HELD + 60)
    door.writes("Thank you!")
    door.c.post(f"/waitlist/{chen}/seat", json={**HOLLY, "table": "A1"})
    door.passes(7200)
    again = door.add()
    assert door.says(again) == NOTHING
    told = door.told_ms()
    assert told[chen] is not None and told[lee] is None and told[again] is None


def test_two_parties_each_say_their_own():
    door = Door()
    chen, lee = door.add(), door.add("Lee", phone="+1 781 555 0177")
    door.tap(lee, A)
    door.passes(HELD)
    door.writes("Be right there", who=LEE)
    assert door.says(chen) == NOTHING
    assert (door.state(lee), door.says(lee)["wrote"]["body"]) == ("sent", "Be right there")
    # and a party that comes later takes nothing from what was sent before it came
    door.passes(60)
    assert door.says(door.add("Ames", phone="781 555 0150")) == NOTHING
    assert (door.state(lee), door.says(lee)["wrote"]["body"]) == ("delivered", "Be right there")
    assert [party for party, at_ms in door.told_ms().items() if at_ms is not None] == [lee]


def test_a_conversation_that_has_a_name_keeps_it():
    door = Door()
    door.texts.name_of = lambda digits: "Patricia Chen" if digits == "7815550142" else ""
    door.tap(door.add("Pat"), A)
    assert door.opens()["thread"]["name"] == "Patricia Chen", "as the orders and the guest list know the number"
    door.tap(door.add("The Lees", phone="781 555 0177"), B)
    assert door.opens(LEE)["thread"]["name"] == "The Lees", "nobody knew the number: as the host wrote it"
    door.passes(HELD)
    door.tap(door.add("Somebody else", phone="781 555 0177"), C, again=True)
    assert door.opens(LEE)["thread"]["name"] == "The Lees"


# --- the list ------------------------------------------------------------------------------------------------


def test_a_list_nobody_changed_reads_as_unchanged():
    door = Door()
    door.tap(door.add(), A)
    door.arrives()
    first = door.c.get("/waitlist", params=HOLLY)
    door.passes(120)
    again = door.c.get("/waitlist", params=HOLLY, headers={"if-none-match": first.headers["etag"]})
    assert again.status_code == 304


def test_the_screens_are_told_of_the_tap_and_of_what_becomes_of_it():
    door = Door()
    chen = door.add()
    told: list[str] = []
    door.app.state.feed.changed = told.append
    door.tap(chen, A)
    assert sorted(set(told)) == ["texts", "waitlist"]
    told.clear()
    door.passes(HELD)
    assert told == ["texts"]
    # and of one that is taken back: the page Texts shows it no more
    lee = door.add("Lee", phone="781 555 0177")
    door.tap(lee, B)
    told.clear()
    door.undo(lee, B)
    assert sorted(set(told)) == ["texts", "waitlist"]


def test_a_screen_that_shows_the_bonus_that_is_due_goes_on_showing_it():
    door = Door()
    chen = door.add()
    r = door.c.post(f"/waitlist/{chen}/text", params={"bonus": "true"}, json={**HOLLY, "id": A})
    for party in (r.json()["waiting"][0], r.json()["party"]):
        assert {"back_due", "first_due", "text"} <= set(party)
    assert "back_due" not in door.tap(chen, A)["waiting"][0], "a screen that did not ask is not told"


def test_a_party_that_was_texted_stands_in_line_no_more_for_the_wait_that_is_suggested():
    door = Door()
    for name in ("Ames", "Brown", "Clark"):  # three parties of four who wait ten minutes each
        party = door.add(name, phone="")
        door.passes(600)
        door.c.post(f"/waitlist/{party}/seat", json={**HOLLY, "table": "A1"})
    chen, lee = door.add(), door.add("Lee", phone="781 555 0177")

    def ahead() -> int:
        rows = door.c.get("/waitlist/suggest").json()["suggest"]
        return next(row["ahead"] for row in rows if row["from"] == 3)

    assert ahead() == 2
    door.tap(chen, A)
    assert ahead() == 1
    door.undo(chen, A)
    assert ahead() == 2
    door.tap(chen, B)
    door.passes(HELD)
    door.c.post(f"/waitlist/{chen}/called", json=HOLLY)  # and called by voice too: still one party
    assert ahead() == 1
    door.phones.refuses = 21614
    door.tap(lee, C)
    door.passes(HELD)
    assert door.state(lee) == "failed" and ahead() == 1, "a text that did not go told nobody"


def test_a_party_called_by_voice_before_its_text_was_told_then():
    door = Door()
    chen = door.add()
    called = door.c.post(f"/waitlist/{chen}/called", json=HOLLY).json()["party"]["called_ms"]
    door.passes(60)
    door.tap(chen, A)
    assert door.told_ms() == {chen: called}


@pytest.mark.parametrize("fault", [psycopg.OperationalError("the connection is closed"), KeyError("state")])
def test_the_list_is_told_when_the_texts_cannot_be_read(monkeypatch, caplog, fault):
    door = Door()
    chen = door.add()
    door.tap(chen, A)

    def broken(*args: Any) -> Any:
        raise fault

    monkeypatch.setattr(door.texts.store, "since", broken)
    assert door.says(chen) is None
    assert "what became of the waiting parties' texts could not be read" in caplog.text
    # the wait to tell the next party is suggested as well, from the calls by voice alone
    assert door.c.get("/waitlist/suggest").status_code == 200
    assert "which parties were texted that their table is ready could not be read" in caplog.text


def test_the_log_says_what_kind_of_text_it_was_and_nothing_of_the_guest(caplog):
    door = Door()
    chen = door.add()
    with caplog.at_level(logging.DEBUG):
        door.tap(chen, A)
        door.undo(chen, A)
        door.tap(chen, B)
        door.passes(HELD)
    logged = "\n".join(record.getMessage() for record in caplog.records if record.name.startswith("pos"))
    assert "a table text was taken back before it went" in logged and "a table text: sent" in logged
    assert "Chen" not in logged and "0142" not in logged


def test_a_hub_whose_database_takes_no_writes_says_so(monkeypatch):
    door = Door()
    chen = door.add()

    def standby(*args: Any, **more: Any) -> Any:
        raise ReadOnlyError("this database is a standby")

    monkeypatch.setattr(door.texts.store, "add", standby)
    r = door.post(chen, id=A)
    assert (r.status_code, r.json()["detail"]) == (503, {"error": "read_only"}) and door.messenger.waiting == 0


# --- the line and the store ----------------------------------------------------------------------------------


def test_taking_one_text_out_of_the_line_leaves_the_others_where_they_stood():
    door = Door()
    parties = [door.add(name, phone=f"781 555 01{n}") for n, name in enumerate(("Ames", "Brown", "Clark"), 50)]
    for n, party in enumerate(parties):
        door.tap(party, f"{n}" * 32)
        door.passes(1)
    assert door.undo(parties[1], "1" * 32).status_code == 200
    assert door.messenger.waiting == 2
    door.passes(HELD - 3)
    assert [to for to, _ in door.sent()] == ["+17815550150"]
    door.passes(1)
    assert [to for to, _ in door.sent()] == ["+17815550150"], "the one that was taken back was due now"
    door.passes(1)
    assert [to for to, _ in door.sent()] == ["+17815550150", "+17815550152"]
    assert door.messenger.take_back("2" * 32, "+17815550152", "") is False, "what went is not in the line"
    assert door.messenger.about()["day"]["texts"] == 2


def test_taking_back_the_first_in_the_line_leaves_the_next_one_due_next():
    door = Door()
    for text_id, after in ((A, 1.0), (B, 3.0), (C, 2.0)):
        door.messenger.deliver(text_id, PAT, f"text {text_id[0]}", after=after)
    assert door.messenger.take_back(A, PAT, f"text {A[0]}")
    door.passes(2)
    assert [body for _, body in door.sent()] == [f"text {C[0]}"]


def test_a_text_that_was_taken_back_does_not_count_for_the_hour(monkeypatch):
    monkeypatch.setattr("pos.twilio.MOST_AN_HOUR", 2)
    door = Door()
    chen = door.add()
    door.tap(chen, A)
    door.passes(HELD)
    for text_id in (B, C, "d" * 32):
        assert door.tap(chen, text_id, again=True)["held"] is not None
        door.undo(chen, text_id)
    assert door.tap(chen, "e" * 32, again=True)["held"] is not None
    door.passes(HELD)
    assert len(door.sent()) == 2
    assert door.tap(chen, "f" * 32, again=True)["held"] is None, "two went in this hour"


def test_a_text_that_went_keeps_its_own_hour_when_the_same_words_are_taken_back(monkeypatch):
    monkeypatch.setattr("pos.twilio.MOST_AN_HOUR", 2)
    door = Door()
    chen = door.add()
    door.writes("Hello")  # the number is known: no text says how to stop, and all have the same words
    door.tap(chen, A)
    door.passes(3000)
    door.tap(chen, B, again=True)
    door.undo(chen, B)
    door.passes(700)  # the hour of the one that went is over
    for text_id in (C, "d" * 32):
        assert door.tap(chen, text_id, again=True)["held"] is not None
    assert len({body for _, body in door.sent()}) == 1


def test_the_texts_of_several_numbers_are_read_at_once_in_the_order_they_were_written_down():
    store = both.store(TextStore, PgTextStore)
    now = at(18)
    for n, (phone, at_ms) in enumerate([(PAT, now), (LEE, now - 1), (PAT, now - MINUTE), ("+17815550199", now)]):
        store.add(Text(f"t{n}", phone, True, "Hi", at_ms, RECEIVED), name=f"n{n}")
    assert [text.text_id for text in store.since([PAT, LEE], now - MINUTE)] == ["t0", "t1", "t2"]
    assert [text.text_id for text in store.since({PAT, LEE}, now - 1)] == ["t0", "t1"]
    assert store.since([], 0) == [] and store.since(["+17815550111"], 0) == []
    store.set_thread(LEE, stopped_ms=now, read_seq=2)
    found = store.bare([PAT, LEE, "+17815550111"])
    assert {phone: (thread.name, thread.read_seq, thread.stopped_ms) for phone, thread in found.items()} == {
        PAT: ("n2", 0, None),
        LEE: ("n1", 2, now),
    }
    assert store.bare([]) == {}
