"""A guest's name, e-mail address and address, typed by hand in the guest list (docs/guest-list.md, "A guest's
name, e-mail and address").

What the POS knows of a guest it reads off their orders, and off the restaurant's list of the customers from
before where it was loaded. A manager puts any of it right from the guest list: what is typed there stands,
on the list, on the guest read closely and on the card of whoever takes their next order. A box that was
emptied takes what was known until then with it. And a number nobody ordered from is typed in with a name: a
guest of the list from then on. The year's guests of `test_guests`, made-up people all of them."""

from __future__ import annotations

import pytest

from pos import customers_before, guest_details
from pos.customers_before import Before
from pos.guest_details import ADDRESS, EMAIL, NAME, GuestDetails, PgGuestDetails, Typed, clean, says, stands

from .. import both as on_both
from ..conftest import server
from .test_day import DSN, EGGROLL, Hub, at
from .test_guest_tags import NOBODY, keep, kept
from .test_guests import LINDA, OMAR, SAM, a_year, guest, guests, one, order
from .test_guests_before import NORA, QUINN, both, from_before

ELM, OAK = "12 Elm St, Winchester, MA 01890", "4 Oak Rd, Winchester, MA 01890"

kept_in = on_both.versions("guest_detail", hubs={"default_guest_details": (GuestDetails, PgGuestDetails)})
"""Every test here is run on both versions of the store, and every hub it builds keeps what was typed in
the one the test is about (tests/both.py, here `on_both`: `both` is the year's guests with the list from before)."""


def card(h: Hub, phone: str) -> dict:
    """What whoever takes this number's call or order is told of it."""
    answer = h.c.get("/customers/lookup", params={"phone": phone}, headers=server(h.c))
    assert answer.status_code == 200, answer.text
    return answer.json()


def typed_in(h: Hub, phone: str, **details) -> dict:
    return kept(h, phone, details=details)


def tagged(report: dict, phone: str) -> dict:
    return next(row for row in report["tagged"] if row["phone"] == phone)


# --- the words themselves ---------------------------------------------------------------------------------


def test_what_is_typed_is_tidied_to_what_the_pos_keeps():
    assert clean(NAME, "  Linda\n Park\t") == "Linda Park"
    assert clean(NAME, "x" * 200) == "x" * guest_details.NAME_MAX
    assert clean(ADDRESS, f"  {ELM}\n") == ELM
    assert clean(ADDRESS, "y" * 500) == "y" * guest_details.ADDRESS_MAX
    assert clean(EMAIL, " linda@ example.com ") == "linda@example.com"
    # nothing typed is nothing kept: the box was emptied
    assert (clean(NAME, "  "), clean(EMAIL, ""), clean(ADDRESS, None)) == ("", "", "")
    # a guest's name here is as long as the one the list of the customers from before keeps, and so on
    assert (guest_details.NAME_MAX, guest_details.EMAIL_MAX, guest_details.ADDRESS_MAX) == (
        customers_before.NAME_MAX,
        customers_before.EMAIL_MAX,
        customers_before.ADDRESS_MAX,
    )


@pytest.mark.parametrize(
    ("what", "text", "problem"),
    [
        (EMAIL, "linda", "not an e-mail address"),
        (EMAIL, "linda@example", "not an e-mail address"),
        (EMAIL, "@example.com", "not an e-mail address"),
        (EMAIL, "linda@@example.com", "not an e-mail address"),
        (EMAIL, "l" * 250 + "@example.com", "not an e-mail address"),
        (NAME, "Linda 4111 1111 1111 1111", "payment card number"),
        (ADDRESS, "12 Elm St 4111-1111-1111-1111", "payment card number"),
        ("birthday", "May 4", "Nobody types"),
    ],
)
def test_what_cannot_be_kept_is_refused_with_the_reason(what, text, problem):
    with pytest.raises(ValueError, match=problem):
        clean(what, text)


def test_what_was_typed_stands_and_an_emptied_box_takes_what_was_known_with_it():
    # nothing typed: the newest order that says it, and the old list for want of one
    assert stands(None, ("Linda P.", 50), "Linda Park") == "Linda P."
    assert stands(None, None, "Linda Park") == "Linda Park"
    assert stands(None, None) == ""
    # typed: it stands, whatever an order says, before it or since
    assert stands(Typed("Linda Chen", "Mike", 60), ("Linda P.", 50), "Linda Park") == "Linda Chen"
    assert stands(Typed("Linda Chen", "Mike", 60), ("Linda P.", 70), "Linda Park") == "Linda Chen"
    # emptied: what was known until then is not said any more; an order opened since is heard
    assert stands(Typed("", "Mike", 60), ("Linda P.", 50), "Linda Park") == ""
    assert stands(Typed("", "Mike", 60), ("Linda P.", 60), "Linda Park") == ""
    assert stands(Typed("", "Mike", 60), ("Linda P.", 61), "Linda Park") == "Linda P."
    assert stands(Typed("", "Mike", 60), None, "Linda Park") == ""


def test_what_was_typed_about_a_number_is_kept_each_thing_with_who_typed_it_and_when():
    details = on_both.store(GuestDetails, PgGuestDetails)
    assert details.of(LINDA) == {} and details.everybody() == {} and not says(details.of(LINDA))
    assert details.put(LINDA, {NAME: "Linda Chen"}, by="Mike", at_ms=5) == {NAME: Typed("Linda Chen", "Mike", 5)}
    details.put(LINDA, {EMAIL: "linda@example.com", ADDRESS: ""}, by="Olive", at_ms=6)
    assert details.of(LINDA) == {
        NAME: Typed("Linda Chen", "Mike", 5),  # not typed again: who typed it stays
        EMAIL: Typed("linda@example.com", "Olive", 6),
        ADDRESS: Typed("", "Olive", 6),  # an emptied box is kept too
    }
    details.put(OMAR, {EMAIL: ""}, by="Mike", at_ms=7)
    assert says(details.of(LINDA)) and not says(details.of(OMAR))  # nothing typed about Omar stands
    assert set(details.everybody()) == {LINDA, OMAR}
    # what nobody types is not kept, and nothing typed writes nothing
    assert details.put(SAM, {"birthday": "May 4"}, by="Mike", at_ms=8) == {} and SAM not in details.everybody()
    details.of(LINDA).pop(NAME)  # what is handed out is a copy
    details.everybody()[LINDA].clear()
    assert details.of(LINDA)[NAME].said == "Linda Chen"
    assert Typed("Linda Chen", "Mike", 5).as_json() == {"said": "Linda Chen", "by": "Mike", "at_ms": 5}


# --- a name ---------------------------------------------------------------------------------------------


def test_a_name_typed_is_the_guests_name_everywhere_whatever_their_orders_say():
    h = a_year()
    assert (guest(guests(h), LINDA)["name"], card(h, LINDA)["name"]) == ("Linda P.", "Linda P.")
    answer = typed_in(h, LINDA, name="  Linda\n Chen ")
    assert answer["guest"]["name"] == "Linda Chen" and answer["guest"]["typed"] is True
    assert answer["typed"] == {"name": {"said": "Linda Chen", "by": "Mike", "at_ms": at(21)}}
    row = guest(guests(h), LINDA)
    assert (row["name"], row["typed"]) == ("Linda Chen", True)
    close = one(h, LINDA)
    assert close["guest"]["name"] == "Linda Chen" and close["typed"] == answer["typed"]
    assert card(h, LINDA)["name"] == "Linda Chen"
    # an order since, under another name: the name typed stands
    order(h, "l6", at(21, 30), LINDA, "L. Park", EGGROLL)
    assert (guest(guests(h), LINDA)["name"], card(h, LINDA)["name"]) == ("Linda Chen", "Linda Chen")
    # and nothing of what the list counts moved by it
    on_both.another_hub()
    plain = guest(guests(a_year()), LINDA)
    assert {k: v for k, v in row.items() if k not in ("name", "typed")} == {
        k: v for k, v in plain.items() if k != "name"
    }


def test_a_row_nobody_typed_anything_about_does_not_say_so():
    h = a_year()
    typed_in(h, LINDA, name="Linda Chen")
    report = guests(h)
    assert all("typed" not in row for row in report["guests"] if row["phone"] != LINDA)
    on_both.another_hub()
    assert "typed" not in guest(guests(a_year()), LINDA)


def test_a_name_whose_box_was_emptied_is_said_only_by_an_order_since():
    h = a_year()
    typed_in(h, LINDA, name="")
    assert (guest(guests(h), LINDA)["name"], card(h, LINDA)["name"]) == ("", "")
    assert "typed" not in guest(guests(h), LINDA)  # nothing typed stands
    assert one(h, LINDA)["typed"] == {"name": {"said": "", "by": "Mike", "at_ms": at(21)}}
    order(h, "l6", at(21, 30), LINDA, "L. Park", EGGROLL)
    assert (guest(guests(h), LINDA)["name"], card(h, LINDA)["name"]) == ("L. Park", "L. Park")


# --- an e-mail address and an address ---------------------------------------------------------------------


def test_an_email_and_an_address_typed_are_what_their_card_and_the_guest_read_closely_say():
    h = a_year()
    order(h, "l0", at(20), LINDA, "Linda P.", EGGROLL, handover="delivery", address=OAK, event_note="Ring twice")
    order(h, "l00", at(20, 30), LINDA, "Linda P.", EGGROLL, email="lp@example.com")
    close = one(h, LINDA)
    assert (close["email"], close["address"], close["typed"]) == ("lp@example.com", OAK, {})
    assert card(h, LINDA)["address_note"] == "Ring twice"
    answer = typed_in(h, LINDA, email=" Linda@Example.com ", address=f" {ELM}\n")
    assert (answer["email"], answer["address"]) == ("Linda@Example.com", ELM)
    assert set(answer["typed"]) == {"email", "address"}
    close, told = one(h, LINDA), card(h, LINDA)
    assert (close["email"], close["address"]) == (told["email"], told["address"]) == ("Linda@Example.com", ELM)
    # what was said for the driver was said of the other address: it does not go with this one
    assert told["address_note"] == ""
    assert close["guest"]["name"] == "Linda P."  # the name is as their orders say: nobody typed one
    # a delivery since, to the old door: the address typed stands
    order(h, "l7", at(21, 30), LINDA, "Linda P.", EGGROLL, handover="delivery", address=OAK, event_note="Ring twice")
    assert (card(h, LINDA)["address"], card(h, LINDA)["address_note"]) == (ELM, "")
    # typed to where the deliveries go: the driver's note is of that address again
    typed_in(h, LINDA, address=OAK)
    assert (card(h, LINDA)["address"], card(h, LINDA)["address_note"]) == (OAK, "Ring twice")


def test_an_emptied_box_takes_what_the_old_list_says_with_it_and_an_order_since_is_heard():
    h = both()  # Linda is on the list from before, with an e-mail address and an address
    assert (card(h, LINDA)["email"], card(h, LINDA)["address"]) == ("linda@example.com", "12 Elm St")
    typed_in(h, LINDA, email="", address="")
    close = one(h, LINDA)
    assert (close["email"], close["address"]) == ("", "") == (card(h, LINDA)["email"], card(h, LINDA)["address"])
    assert "typed" not in guest(guests(h), LINDA)
    order(h, "l8", at(21, 30), LINDA, "Linda P.", EGGROLL, email="new@example.com", handover="delivery", address=OAK)
    assert (card(h, LINDA)["email"], card(h, LINDA)["address"]) == ("new@example.com", OAK)


@pytest.mark.parametrize(
    ("details", "problem"),
    [
        ({"email": "linda"}, "not an e-mail address"),
        ({"name": "Linda 4111 1111 1111 1111"}, "payment card number"),
        ({"name": "Linda Chen", "address": "4111111111111111"}, "payment card number"),
    ],
)
def test_what_cannot_be_kept_is_refused_in_a_sentence_and_nothing_of_it_is_kept(details, problem):
    h = a_year()
    answer = keep(h, LINDA, details=details, note="Side door", tags=["VIP"])
    assert answer.status_code == 422 and answer.json()["detail"]["error"] == "bad_value"
    assert problem in answer.json()["detail"]["message"]
    close = one(h, LINDA)
    assert (close["typed"], close["guest"]["note"], close["guest"]["tags"]) == ({}, "", [])
    assert h.c.app.state.guest_details.everybody() == {}


def test_only_what_is_sent_is_written_and_each_thing_keeps_who_typed_it_last():
    h = a_year()
    typed_in(h, LINDA, name="Linda Chen", email="linda@example.com")
    h.now = at(21, 10)
    answer = typed_in(h, LINDA, name="Linda Chen", address=ELM)  # the name as it was typed before
    assert {what: said["at_ms"] for what, said in answer["typed"].items()} == {
        "name": at(21),
        "email": at(21),
        "address": at(21, 10),
    }
    assert (answer["email"], answer["address"], answer["guest"]["name"]) == ("linda@example.com", ELM, "Linda Chen")
    # the note and the tags are written by the same call, and are not touched where they are not sent
    answer = kept(h, LINDA, note="Side door", tags=["VIP"], details={"email": "l.chen@example.com"})
    assert (answer["note"], answer["tags"], answer["email"]) == ("Side door", ["VIP"], "l.chen@example.com")
    assert answer["guest"]["note"] == "Side door" and answer["guest"]["tags"] == ["VIP"]
    answer = typed_in(h, LINDA, address="")
    assert (answer["note"], answer["tags"], answer["address"]) == ("Side door", ["VIP"], "")


def test_a_screen_from_before_the_details_is_answered_as_it_always_was():
    h = a_year()
    typed_in(h, LINDA, name="Linda Chen")
    answer = kept(h, LINDA, note="Side door", tags=["VIP"])
    assert set(answer) == {"phone", "note", "note_by", "note_ms", "tags", "tags_by", "tags_ms"}
    assert one(h, LINDA)["guest"]["name"] == "Linda Chen"  # and what was typed stays


def test_typing_about_a_guest_is_for_whoever_may_read_the_list():
    h = a_year()
    assert keep(h, LINDA, headers={}, details={"name": "Linda Chen"}).status_code == 401
    assert keep(h, "12345", details={"name": "Nobody"}).status_code == 422  # no phone number
    assert h.c.app.state.guest_details.everybody() == {}


def test_the_list_says_what_a_name_an_email_and_an_address_are_held_to():
    report = guests(a_year())
    assert (report["name_max"], report["email_max"], report["address_max"]) == (60, 254, 200)


# --- a guest typed in by hand ---------------------------------------------------------------------------


def test_a_number_typed_in_with_a_name_is_a_guest_of_the_list_who_never_ordered():
    h = a_year()
    plain = guests(h)
    assert keep(h, NOBODY).status_code == 200 and guests(h)["tagged"] == []  # a number alone is nobody
    assert h.c.get(f"/reports/guests/{NOBODY}", headers=h.manager()).status_code == 404
    answer = typed_in(h, NOBODY, name="Ana Novak", email="ana@example.com", address=ELM)
    row = {
        "phone": NOBODY,
        "name": "Ana Novak",
        "note": "",
        "tags": [],
        "visits": 0,
        "spent": "0.00",
        "per_visit": None,
        "paid": 0,
        "last": None,
        "first": None,
        "since_ms": None,
        "orders_ever": 0,
        "lately": 0,
        "regular": False,
        "lapsed": False,
        "new": False,
        "favourites": [],
        "points": 0,
        "points_spent": 0,
        "back_waits": 0,
        "back_away": None,
        "typed": True,
    }
    assert answer["guest"] == row and (answer["email"], answer["address"]) == ("ana@example.com", ELM)
    report = guests(h)
    assert report["tagged"] == [row]
    # in no total, on no tag, and the guests who ordered are as they were
    assert (report["totals"], report["tags"], report["guests"]) == (plain["totals"], plain["tags"], plain["guests"])
    close = one(h, NOBODY)
    assert (close["guest"], close["latest"], close["email"], close["address"]) == (row, [], "ana@example.com", ELM)
    # whoever takes their first call is told who it is
    told = card(h, NOBODY)
    assert (told["known"], told["name"], told["email"], told["address"], told["orders"]) == (
        True,
        "Ana Novak",
        "ana@example.com",
        ELM,
        0,
    )


def test_a_guest_typed_in_is_tagged_and_noted_like_anybody_and_stands_among_the_others_by_name():
    h = a_year()
    kept(h, NOBODY, tags=["VIP"], name="Novak, party of 4")  # tagged from their reservation, under its name
    typed_in(h, "7815550198", name="Zed Young")
    typed_in(h, "7815550197", name="abe Old")
    assert [row["name"] for row in guests(h)["tagged"]] == ["abe Old", "Novak, party of 4", "Zed Young"]
    # the name typed stands over the one they were tagged by
    typed_in(h, NOBODY, name="Ana Novak")
    kept(h, "7815550198", note="Side door", tags=["VIP"])
    report = guests(h)
    assert [(row["name"], row["tags"], row["note"]) for row in report["tagged"]] == [
        ("abe Old", [], ""),
        ("Ana Novak", ["VIP"], ""),
        ("Zed Young", ["VIP"], "Side door"),
    ]
    assert {row["tag"]: row["guests"] for row in report["tags"]}["VIP"] == 0  # counted among the guests who ordered


def test_a_guest_typed_in_is_out_of_the_list_once_nothing_typed_about_them_stands():
    h = a_year()
    typed_in(h, NOBODY, name="Ana Novak", email="ana@example.com")
    answer = typed_in(h, NOBODY, name="")
    assert answer["guest"]["name"] == "" and answer["guest"]["typed"] is True  # the e-mail address still stands
    answer = typed_in(h, NOBODY, email="")
    assert answer["guest"] is None and (answer["email"], answer["address"]) == ("", "")
    assert guests(h)["tagged"] == []
    assert h.c.get(f"/reports/guests/{NOBODY}", headers=h.manager()).status_code == 404
    assert card(h, NOBODY)["known"] is False
    # and with their first order they are a guest like anybody, under the name on it
    order(h, "n1", at(21, 30), NOBODY, "Ana", EGGROLL)
    assert (guest(guests(h), NOBODY)["name"], "typed" in guest(guests(h), NOBODY)) == ("Ana", False)


def test_a_guest_typed_in_who_then_orders_is_a_guest_of_the_year_under_the_name_typed():
    h = a_year()
    typed_in(h, NOBODY, name="Ana Novak")
    order(h, "n1", at(21, 30), NOBODY, "Ana", EGGROLL)
    report = guests(h)
    row = guest(report, NOBODY)
    assert report["tagged"] == [] and (row["name"], row["visits"], row["typed"]) == ("Ana Novak", 1, True)


# --- the customers from before this POS -------------------------------------------------------------------


def test_a_customer_from_before_keeps_their_row_under_the_name_typed():
    h = both()
    was = from_before(guests(h), NORA)
    answer = typed_in(h, NORA, name="Nora Quist-Lund", email="nora@example.com")
    report = guests(h)
    row = from_before(report, NORA)
    assert row == {**was, "name": "Nora Quist-Lund", "typed": True}
    assert report["tagged"] == [] and len(report["before"]) == 5  # still one of them, and listed once
    assert answer["guest"]["orders_before"] == 38 and answer["guest"]["name"] == "Nora Quist-Lund"
    assert (one(h, NORA)["email"], card(h, NORA)["email"]) == ("nora@example.com", "nora@example.com")
    # the others are the rows they were
    assert from_before(report, QUINN) == {"phone": QUINN, "name": "Quinn Abbot"}


def test_a_customer_from_before_whose_name_was_emptied_is_called_by_their_number():
    h = both()
    typed_in(h, NORA, name="")
    row = from_before(guests(h), NORA)
    assert "name" not in row and "typed" not in row
    assert card(h, NORA)["name"] == ""
    # loading the list again does not bring it back: what was typed is kept apart from the list
    h.c.app.state.customers_before.replace([Before(NORA, "Nora Quist", orders=38)], at_ms=at(21, 30))
    assert "name" not in from_before(guests(h), NORA)


# --- the hub that only reads, and PostgreSQL --------------------------------------------------------------


def test_a_standby_hub_says_so_and_the_terminal_tries_the_other(monkeypatch: pytest.MonkeyPatch):
    h = a_year()

    def standby(*args, **kwargs):
        raise guest_details.ReadOnlyError("this database is a standby")

    monkeypatch.setattr(h.c.app.state.guest_details, "put", standby)
    answer = keep(h, LINDA, details={"name": "Linda Chen"})
    assert (answer.status_code, answer.json()["detail"]) == (503, {"error": "read_only"})


@on_both.only("postgres")
def test_what_was_typed_is_kept_in_postgresql_the_same_way():
    import psycopg

    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS guest_detail, schema_migrations")
    details = PgGuestDetails(DSN)
    try:
        assert details.of(LINDA) == {} and details.everybody() == {}
        assert details.put(LINDA, {NAME: "Linda Chen"}, by="Mike", at_ms=5) == {NAME: Typed("Linda Chen", "Mike", 5)}
        details.put(LINDA, {EMAIL: "linda@example.com", ADDRESS: ""}, by="Olive", at_ms=6)
        details.put(OMAR, {NAME: "Omar"}, by="Mike", at_ms=7)
        details.put(OMAR, {NAME: ""}, by="Olive", at_ms=8)  # emptied: the latest word stands, and who said it
        assert details.put(SAM, {"birthday": "May 4"}, by="Mike", at_ms=9) == {}
        wanted = {
            LINDA: {
                NAME: Typed("Linda Chen", "Mike", 5),
                EMAIL: Typed("linda@example.com", "Olive", 6),
                ADDRESS: Typed("", "Olive", 6),
            },
            OMAR: {NAME: Typed("", "Olive", 8)},
        }
        assert details.everybody() == wanted and details.of(LINDA) == wanted[LINDA]
    finally:
        details.close()
    again = PgGuestDetails(DSN)  # after a restart
    try:
        assert again.everybody() == wanted
    finally:
        again.close()
    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS guest_detail, schema_migrations")
