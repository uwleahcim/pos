"""The customers the restaurant had before this POS (docs/customer-list.md): the sheet as it is read, the
list as it is kept, the notes that come with it, what the card of a number on it says, and what the hub's
terminal says of a load. Everybody here is made up."""

from __future__ import annotations

import io
import os
from datetime import date, datetime

import pytest
from fastapi.testclient import TestClient

from pos import localtime
from pos.api.app import create_app
from pos.customers import CustomerNotes
from pos.customers_before import (
    BY,
    NAME_MAX,
    Before,
    CustomersBefore,
    ReadOnlyError,
    looks_like_a_card,
    main,
    read_sheet,
)
from pos.menu.service import MenuService, load_definitions
from pos.printing.service import PrintService
from pos.sync.oplog import OpStore
from pos.tax import massachusetts

from ..conftest import T0
from .test_customers import NOW, card, order, payload
from .test_menu_orders import DINNER, GTC_QUART

DSN = os.environ.get("POS_TEST_DATABASE_URL")

LINDA, OMAR, NOVAK = "7815550101", "6175550102", "3395550103"
HEAD = "phone,name,email,address,note,orders,first_seen,last_seen\n"
SHEET = (
    HEAD
    + '(781) 555-0101,Linda Park,linda@example.com,"12 Elm St, Winchester, MA 01890",'
    + "NO MSG; SIDE DOOR,118,2005-10-02,2026-11-03\n"
    + "+16175550102,Omar,,,,2,,2026-10-30\n"
    + "339 555 0103,,novak@example.com,,,0,,\n"
)


def sheet(text: str = SHEET):
    return read_sheet(io.StringIO(text))


def test_a_sheet_is_read_a_row_a_phone_number():
    read = sheet()
    assert read.lines == 3 and not read.left_out and read.cards == 0
    assert read.rows == [
        Before(
            LINDA,
            "Linda Park",
            "linda@example.com",
            "12 Elm St, Winchester, MA 01890",
            118,
            date(2005, 10, 2),
            date(2026, 11, 3),
        ),
        Before(OMAR, "Omar", "", "", 2, None, date(2026, 10, 30)),
        Before(NOVAK, "", "novak@example.com", "", 0, None, None),
    ]
    assert read.notes == {LINDA: "NO MSG; SIDE DOOR"}


def test_the_headings_are_found_whatever_their_capitals_and_other_columns_are_not_read():
    read = sheet("Marketing_OK,Name,PHONE , Spent\nyes,Linda,7815550101,12.00\n")
    assert read.rows == [Before(LINDA, "Linda")]


def test_a_sheet_a_spreadsheet_saved_again_is_read_too():
    """Excel's "CSV UTF-8" puts a mark before the first heading, which is `phone` in the combined sheet:
    read as part of the name, the sheet had no phone column and nobody could be loaded from it."""
    read = sheet("\ufeffphone,name\r\n7815550101,Linda\r\n")
    assert read.rows == [Before(LINDA, "Linda")]


def test_a_sheet_with_no_phone_column_is_no_customer_list():
    with pytest.raises(ValueError, match="phone"):
        sheet("name,email\nLinda,linda@example.com\n")
    with pytest.raises(ValueError, match="phone"):
        sheet("")


def test_a_row_with_no_number_and_a_number_a_second_time_are_left_out():
    read = sheet(
        HEAD + "781DOOR-LISA,Lisa,,,,1,,\n55,Short,,,,1,,\n7815550101,Linda,,,,1,,\n1 781 555 0101,Lin,,,,9,,\n"
    )
    assert [row.name for row in read.rows] == ["Linda"]  # the first row of a number stands
    assert read.left_out == {"no phone number": 2, "a number that is in the sheet already": 1}
    assert read.lines == 4


def test_a_number_from_abroad_is_kept_by_all_its_digits():
    assert sheet(HEAD + "+44 7700 900123,Ana,,,,1,,\n").rows[0].phone == "447700900123"
    assert sheet(HEAD + "1234567890123456,Nobody,,,,1,,\n").rows == []  # sixteen digits is no number


def test_each_text_is_put_on_one_line_and_cut_to_what_the_pos_keeps():
    long = "A" * 200
    read = sheet(HEAD + f'7815550101,"  Linda\n Park\t",,"12  Elm St,\n Winchester","{long}",1,,\n')
    (row,) = read.rows
    assert row.name == "Linda Park" and row.address == "12 Elm St, Winchester"
    assert read.notes[LINDA] == "A" * 120
    assert len(sheet(HEAD + f"7815550101,{long},,,,1,,\n").rows[0].name) == NAME_MAX


def test_what_is_no_email_address_is_not_kept_as_one():
    for wrong in ("linda", "linda@", "@example.com", "linda@example", "a b@example.com x", "l" * 250 + "@example.com"):
        kept = sheet(HEAD + f"7815550101,Linda,{wrong},,,1,,\n").rows[0].email
        assert kept in ("", "ab@example.comx"), wrong  # spaces go, as on an order; the rest is refused whole
    assert sheet(HEAD + "7815550101,Linda, Linda@Example.com ,,,1,,\n").rows[0].email == "Linda@Example.com"


CARD = "4111-1111-1111-1111*12/29*123"  # a test number of the card networks, nobody's card


@pytest.mark.parametrize("column", ["name", "address", "note"])
def test_a_text_that_looks_like_a_card_number_is_never_kept(column):
    cells = {"name": "Linda", "address": "12 Elm St", "note": "NO MSG"}
    cells[column] = CARD
    read = sheet(HEAD + f"7815550101,{cells['name']},,{cells['address']},{cells['note']},1,,\n")
    (row,) = read.rows
    assert read.cards == 1
    assert "4111" not in f"{row} {read.notes}"
    kept = {"name": row.name, "address": row.address, "note": read.notes.get(LINDA, "")}
    assert kept[column] == "" and all(kept[other] == cells[other] for other in cells if other != column)


def test_what_a_card_number_looks_like():
    for card_like in ("4111111111111111", "4111 1111 1111 1111", "3782-822463-10005", "NO MSG 4111-1111-1111-1111 XX"):
        assert looks_like_a_card(card_like), card_like
    for plain in ("12 Elm St, Winchester, MA 01890", "781 555 0101 or 617 555 0102", "N14 A11 A13+24", "$10 CREDIT"):
        assert not looks_like_a_card(plain), plain


def test_how_often_they_ordered_is_one_column_or_the_two_of_the_combined_sheet():
    two = "phone,orders_old_pos,orders_website\n7815550101,118,12\n6175550102,,3\n3395550103,x,\n"
    assert [row.orders for row in sheet(two).rows] == [130, 3, 0]
    both = "phone,orders,orders_old_pos,orders_website\n7815550101,130,118,12\n"
    assert sheet(both).rows[0].orders == 130  # the one column is the count; the two are not added to it
    assert [row.orders for row in sheet("phone,orders\n7815550101,-4\n6175550102,999999999\n").rows] == [0, 0]


def test_a_day_is_a_day_a_customer_can_have_ordered_on(monkeypatch):
    monkeypatch.setattr(localtime, "today", lambda: date(2026, 12, 2))
    days = "phone,first_seen,last_seen\n"
    read = sheet(
        days
        + "7815550101,1980-01-04,2026-11-03\n"  # the old system's clock was wrong
        + "6175550102,03/31/23,2027-01-01\n"  # not written as a day; still to come
        + "3395550103,2026-11-08,2025-01-01\n"  # the first after the last
    )
    assert [(row.first_day, row.last_day) for row in read.rows] == [
        (None, date(2026, 11, 3)),
        (None, None),
        (None, date(2025, 1, 1)),
    ]


# ------------------------------------------------------------------------------------------- the list


def test_loading_a_list_puts_the_hubs_in_step_with_it():
    before = CustomersBefore()
    assert before.get(LINDA) is None and before.count() == 0
    assert before.replace(sheet().rows, at_ms=5) == {"new": 3, "changed": 0, "same": 0, "gone": 0}
    assert before.count() == 3
    assert before.get(LINDA) == {
        "name": "Linda Park",
        "email": "linda@example.com",
        "address": "12 Elm St, Winchester, MA 01890",
        "orders": 118,
        "first_day": date(2005, 10, 2),
        "last_day": date(2026, 11, 3),
    }
    # the sheet again, with one row changed, one gone and one new
    later = [Before(LINDA, "Linda Park-Lee", orders=119), Before(OMAR, "Omar", orders=2, last_day=date(2026, 10, 30))]
    later.append(Before("2125550104", "Zed"))
    assert before.replace(later, at_ms=6) == {"new": 1, "changed": 1, "same": 1, "gone": 1}
    assert before.get(LINDA)["name"] == "Linda Park-Lee" and before.get(LINDA)["email"] == ""
    assert before.get(NOVAK) is None and before.count() == 3


def test_asking_what_a_load_would_take_changes_nothing():
    before = CustomersBefore()
    before.replace([Before(LINDA, "Linda")], at_ms=5)
    assert before.replace(sheet().rows, at_ms=6, apply=False) == {"new": 2, "changed": 1, "same": 0, "gone": 0}
    assert before.count() == 1 and before.get(LINDA)["name"] == "Linda"


# ------------------------------------------------------------------------------------------ the notes


def test_a_lists_note_is_kept_where_the_number_has_none_of_its_own():
    notes = CustomerNotes()
    notes.put(OMAR, "side door", by="Amy", at_ms=1)  # somebody wrote this one in the POS
    notes.put(NOVAK, "", by="Ben", at_ms=2)  # and took this one off
    listed = {LINDA: "NO MSG", OMAR: "BROWN RICE", NOVAK: "NUT ALLERGY"}
    assert notes.fill(listed, by=BY, at_ms=9) == {"written": 1, "same": 0, "kept": 2, "gone": 0}
    assert notes.get(LINDA) == {"note": "NO MSG", "by": BY, "at_ms": 9}
    assert notes.get(OMAR)["note"] == "side door" and notes.get(NOVAK)["note"] == ""


def test_a_second_load_changes_only_the_notes_the_list_wrote_and_nobody_touched():
    notes = CustomerNotes()
    notes.fill({LINDA: "NO MSG", OMAR: "BROWN RICE", NOVAK: "NUT ALLERGY"}, by=BY, at_ms=9)
    notes.put(OMAR, "brown rice, extra duck sauce", by="Amy", at_ms=10)  # a person changed it since
    again = {LINDA: "NO MSG", OMAR: "BROWN RICE", NOVAK: "TREE NUT ALLERGY"}
    assert notes.fill(again, by=BY, at_ms=11, apply=False) == {"written": 1, "same": 1, "kept": 1, "gone": 0}
    assert notes.get(NOVAK)["note"] == "NUT ALLERGY"  # asked only
    assert notes.fill(again, by=BY, at_ms=11) == {"written": 1, "same": 1, "kept": 1, "gone": 0}
    assert notes.get(NOVAK) == {"note": "TREE NUT ALLERGY", "by": BY, "at_ms": 11}
    assert notes.get(OMAR)["by"] == "Amy" and notes.get(LINDA)["at_ms"] == 9  # the same note is not written again


def test_a_note_the_next_sheet_no_longer_has_goes_where_it_is_still_the_lists_own():
    """The sheet is the whole list, its notes too: a note that was put right by leaving it out of the sheet
    must not stay on the hub for ever. What a person wrote, or changed, is theirs and stays."""
    notes = CustomerNotes()
    notes.fill({LINDA: "NO MSG", OMAR: "BROWN RICE", NOVAK: "NUT ALLERGY"}, by=BY, at_ms=9)
    notes.put(OMAR, "brown rice, extra duck sauce", by="Amy", at_ms=10)
    assert notes.fill({NOVAK: "NUT ALLERGY"}, by=BY, at_ms=11, apply=False)["gone"] == 1
    assert notes.get(LINDA)["note"] == "NO MSG"  # asked only
    assert notes.fill({NOVAK: "NUT ALLERGY"}, by=BY, at_ms=11) == {"written": 0, "same": 1, "kept": 0, "gone": 1}
    assert notes.get(LINDA) == {"note": "", "by": BY, "at_ms": 11}
    assert notes.get(OMAR)["note"] == "brown rice, extra duck sauce"
    # taken off once: the next load has nothing to take off, and a sheet that has the note again writes it
    assert notes.fill({NOVAK: "NUT ALLERGY"}, by=BY, at_ms=12)["gone"] == 0
    assert notes.fill({LINDA: "NO MSG", NOVAK: "NUT ALLERGY"}, by=BY, at_ms=13)["written"] == 1
    assert notes.get(LINDA)["note"] == "NO MSG"


# ------------------------------------------------------------------------------------------- the card


def client(before: CustomersBefore, notes: CustomerNotes | None = None) -> TestClient:
    return TestClient(
        create_app(
            OpStore(physical=lambda: NOW),
            menu=MenuService(load_definitions("restaurant"), now=lambda: DINNER),
            taxes=massachusetts(),
            printing=PrintService([]),
            customers=notes,
            customers_before=before,
        )
    )


def listed() -> CustomersBefore:
    before = CustomersBefore()
    before.replace(sheet().rows, at_ms=5)
    return before


def noon(day: date) -> int:
    return int(datetime(day.year, day.month, day.day, 12, tzinfo=localtime.zone()).timestamp() * 1000)


def test_a_number_on_the_list_is_known_before_its_first_order_here():
    c = client(listed())
    linda = card(c, "(781) 555-0101")
    assert linda["known"] is True
    assert (linda["name"], linda["email"]) == ("Linda Park", "linda@example.com")
    assert linda["address"] == "12 Elm St, Winchester, MA 01890" and linda["address_note"] == ""
    assert linda["before"] == {"orders": 118, "first_ms": noon(date(2005, 10, 2)), "last_ms": noon(date(2026, 11, 3))}
    # no order was placed here: what the card says of this POS's own orders is what it always said
    assert (linda["orders"], linda["first_ms"], linda["last_ms"], linda["recent"]) == (0, None, None, [])
    omar = card(c, OMAR)
    assert omar["before"] == {"orders": 2, "first_ms": None, "last_ms": noon(date(2026, 10, 30))}
    assert card(c, NOVAK)["before"] == {"orders": 0, "first_ms": None, "last_ms": None}


def test_a_number_the_list_does_not_have_is_as_before():
    c = client(listed())
    nobody = card(c, "2125550199")
    assert nobody["known"] is False and nobody["before"] is None and nobody["name"] == ""
    assert card(c, "55")["before"] is None  # too short to be anybody's
    plain = TestClient(create_app(OpStore(physical=lambda: NOW), taxes=massachusetts(), printing=PrintService([])))
    assert card(plain, LINDA)["before"] is None and card(plain, LINDA)["known"] is False  # a hub with no list


def test_what_was_said_on_an_order_here_is_newer_than_the_list():
    c = client(listed())
    order(
        c,
        "o1",
        1000,
        GTC_QUART,
        name="Linda P.",
        email="lp@example.org",
        handover="delivery",
        address="9 Oak Rd, Winchester, MA 01890",
    )
    linda = card(c, LINDA)
    assert (linda["name"], linda["email"]) == ("Linda P.", "lp@example.org")
    assert linda["address"] == "9 Oak Rd, Winchester, MA 01890"
    assert linda["orders"] == 1 and linda["first_ms"] == linda["last_ms"] == T0 + 1000
    assert linda["before"]["orders"] == 118  # and what the list knows is still said beside it


def test_the_list_fills_what_an_order_here_left_empty():
    c = client(listed())
    order(c, "o1", 1000, GTC_QUART, name="")  # a pickup with a number and nothing else
    linda = card(c, LINDA)
    assert (linda["name"], linda["email"]) == ("Linda Park", "linda@example.com")
    assert linda["address"] == "12 Elm St, Winchester, MA 01890" and linda["orders"] == 1


def test_the_lists_name_is_theirs_before_what_the_bar_called_a_tab():
    c = client(listed())
    tab = payload("t1", "open", "create", 1000, order_type="dine_in", tab=True, customer_name="Blue shirt", phone=LINDA)
    sent = c.post("/orders/t1/ops", json=[tab])
    assert sent.status_code == 202 and sent.json()["refused"] == []
    assert card(c, LINDA)["name"] == "Linda Park"
    assert card(c, LINDA)["orders"] == 1


def test_a_note_that_came_with_the_list_is_the_customers_note():
    notes = CustomerNotes()
    notes.fill(sheet().notes, by=BY, at_ms=9)
    c = client(listed(), notes)
    assert card(c, LINDA)["note"] == "NO MSG; SIDE DOOR"
    saved = c.put(f"/customers/{LINDA}", json={"note": "no MSG, side door, rings twice", "by": "Amy"})
    assert saved.status_code == 200
    assert card(c, LINDA)["note"] == "no MSG, side door, rings twice"


# ------------------------------------------------------------------------------------ the hub's terminal


def run(*argv: str, text: str = SHEET, before: CustomersBefore, notes: CustomerNotes, capsys) -> tuple[int, str, str]:
    code = main(list(argv), stdin=io.StringIO(text), before=before, notes=notes)
    said = capsys.readouterr()
    return code, said.out, said.err


def test_a_load_is_first_only_counted_then_done(capsys):
    before, notes = CustomersBefore(), CustomerNotes()
    code, out, err = run("import", before=before, notes=notes, capsys=capsys)
    assert code == 0 and err == ""
    assert "The sheet: 3 rows, 3 customers with a phone number." in out
    assert "Would add 3, change 0, take off 0" in out and "1 would be written" in out
    assert "Nothing was changed" in out and "--apply" in out
    assert before.count() == 0 and notes.written() == {}

    code, out, err = run("import", "--apply", before=before, notes=notes, capsys=capsys)
    assert code == 0 and err == ""
    assert "Added 3, changed 0, took off 0" in out and "1 written" in out and "Done." in out
    assert before.count() == 3 and notes.get(LINDA)["note"] == "NO MSG; SIDE DOOR"

    code, out, _ = run("import", "--apply", before=before, notes=notes, capsys=capsys)  # the same sheet again
    assert code == 0 and "Added 0, changed 0, took off 0 (no longer in the sheet); 3 already" in out
    assert "0 written; 1 already there; 0 left alone" in out


def test_the_terminal_names_nobody(capsys):
    """What is printed stays on the hub's screen and in whatever scrolls back there: counts, and no
    customer."""
    before, notes = CustomersBefore(), CustomerNotes()
    text = SHEET + f"2125550104,{CARD},,,,1,,\n,No Number,,,,1,,\n"
    said = ""
    for argv in (("import",), ("import", "--apply"), ("status",), ("forget",)):
        code, out, err = run(*argv, text=text, before=before, notes=notes, capsys=capsys)
        assert code == 0
        said += out + err
    for private in ("Linda", "Park", "Omar", "example.com", "Elm St", "NO MSG", "555", "4111", "No Number"):
        assert private not in said, private
    assert "1 with no phone number" in said and "1 text that looks like a payment card number" in said


def test_status_and_forget(capsys):
    before, notes = CustomersBefore(), CustomerNotes()
    code, out, _ = run("status", before=before, notes=notes, capsys=capsys)
    assert code == 0 and "No customers from before this POS" in out and "hubctl customers import" in out
    run("import", "--apply", before=before, notes=notes, capsys=capsys)
    code, out, _ = run("status", before=before, notes=notes, capsys=capsys)
    assert code == 0 and out.startswith("3 customers from before this POS are on this hub.")
    notes.put(OMAR, "side door", by="Amy", at_ms=5)  # somebody wrote this one in the POS
    code, out, _ = run("forget", before=before, notes=notes, capsys=capsys)
    assert code == 0 and "Took off 3 customers" in out and "1 note that came with them" in out
    assert before.count() == 0
    assert notes.get(LINDA)["note"] == ""  # the list's own note goes with the list
    assert notes.get(OMAR)["note"] == "side door"  # a person's stays


@pytest.mark.parametrize(
    "text",
    ["", "name,email\nLinda,linda@example.com\n", HEAD, HEAD + ",Linda,,,,1,,\n", "phone\n" + "x\n" * 5],
)
def test_a_file_that_is_no_customer_list_changes_nothing(capsys, text):
    """An empty file, or the wrong one, must not empty the hub's list: taking the list off is `forget`."""
    before, notes = listed(), CustomerNotes()
    code, out, err = run("import", "--apply", text=text, before=before, notes=notes, capsys=capsys)
    assert code == 1 and out == "" and "Nothing was changed" in err
    assert before.count() == 3


@pytest.mark.parametrize("argv", [["import", "--now"], ["import", "--apply", "x"], ["status", "--apply"], ["load"]])
def test_anything_else_is_not_a_command(capsys, argv):
    before = listed()
    assert main(argv, stdin=io.StringIO(SHEET), before=before, notes=CustomerNotes()) == 2
    assert "usage" in capsys.readouterr().err and before.count() == 3


def test_a_standby_says_so(capsys):
    class Standby(CustomersBefore):
        def _write(self, put, gone, at_ms):
            raise ReadOnlyError("this database is a standby")

    code, out, err = run("import", "--apply", before=Standby(), notes=CustomerNotes(), capsys=capsys)
    assert code == 1 and "standby" in err and "Nothing was changed" in err


# ------------------------------------------------------------------------------------------ PostgreSQL


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_the_list_is_kept_in_postgresql_the_same_way():
    import psycopg

    from pos.customers_before import PgCustomersBefore

    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS customer_before, schema_migrations")
    before = PgCustomersBefore(DSN)
    try:
        assert before.get(LINDA) is None and before.count() == 0
        assert before.replace(sheet().rows, at_ms=5, apply=False) == {"new": 3, "changed": 0, "same": 0, "gone": 0}
        assert before.count() == 0
        assert before.replace(sheet().rows, at_ms=5) == {"new": 3, "changed": 0, "same": 0, "gone": 0}
        assert before.get(LINDA) == {
            "name": "Linda Park",
            "email": "linda@example.com",
            "address": "12 Elm St, Winchester, MA 01890",
            "orders": 118,
            "first_day": date(2005, 10, 2),
            "last_day": date(2026, 11, 3),
        }
        assert before.get(OMAR)["first_day"] is None and before.get(OMAR)["last_day"] == date(2026, 10, 30)
        assert before.replace(sheet().rows, at_ms=6) == {"new": 0, "changed": 0, "same": 3, "gone": 0}
        later = [Before(LINDA, "Linda Park-Lee", orders=119), Before("2125550104", "Zed")]
        assert before.replace(later, at_ms=7) == {"new": 1, "changed": 1, "same": 0, "gone": 2}
    finally:
        before.close()
    again = PgCustomersBefore(DSN)  # after a restart
    try:
        assert again.count() == 2 and again.get(LINDA)["name"] == "Linda Park-Lee" and again.get(OMAR) is None
        with psycopg.connect(DSN) as conn:
            assert conn.execute("SELECT loaded_ms FROM customer_before ORDER BY phone").fetchall() == [(7,), (7,)]
    finally:
        again.close()
    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS customer_before, schema_migrations")


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_the_hub_that_is_running_reads_what_the_terminal_loaded():
    """The guest list reads the whole list each time it is opened, so the hub keeps what it read; and the
    list is loaded by another program (`hubctl customers`), which the hub is not told of."""
    import psycopg

    from pos.customers_before import PgCustomersBefore

    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS customer_before, schema_migrations")
    hub, terminal = PgCustomersBefore(DSN), PgCustomersBefore(DSN)
    try:
        assert hub.everybody() == {}
        terminal.replace(sheet().rows, at_ms=5)
        first = hub.everybody()
        assert set(first) == {LINDA, OMAR, NOVAK} and hub.of(LINDA) == first[LINDA]
        assert first[LINDA].orders == 118 and first[LINDA].first_day == date(2005, 10, 2)
        # read again with nothing loaded since: the same, and whoever changes what they were handed
        # changes nothing the hub keeps
        first.clear()
        assert set(hub.everybody()) == {LINDA, OMAR, NOVAK}
        # a customer changed, one added and two gone
        terminal.replace([Before(LINDA, "Linda Park-Lee", orders=119), Before("2125550104", "Zed")], at_ms=7)
        assert {phone: one.name for phone, one in hub.everybody().items()} == {
            LINDA: "Linda Park-Lee",
            "2125550104": "Zed",
        }
        # one taken off and nothing else: no row is newer than before
        terminal.replace([Before(LINDA, "Linda Park-Lee", orders=119)], at_ms=8)
        assert set(hub.everybody()) == {LINDA}
        terminal.replace([], at_ms=9)  # `forget`
        assert hub.everybody() == {} and hub.of(LINDA) is None
    finally:
        hub.close()
        terminal.close()
    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS customer_before, schema_migrations")


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_a_database_that_takes_no_writes_keeps_its_list_and_says_so():
    import psycopg

    from pos.customers_before import PgCustomersBefore

    from ..migrations.conftest import with_options

    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS customer_before, schema_migrations")
    first = PgCustomersBefore(DSN)
    try:
        first.replace([Before(LINDA, "Linda")], at_ms=5)
    finally:
        first.close()
    standby = PgCustomersBefore(with_options(DSN, "default_transaction_read_only=on"))
    try:
        assert standby.get(LINDA)["name"] == "Linda" and standby.count() == 1
        assert standby.replace(sheet().rows, at_ms=6, apply=False)["new"] == 2  # asking is no write
        with pytest.raises(ReadOnlyError):
            standby.replace(sheet().rows, at_ms=6)
        with pytest.raises(ReadOnlyError):
            standby.replace([], at_ms=6)
        assert standby.count() == 1
    finally:
        standby.close()
    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS customer_before, schema_migrations")


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_a_lists_notes_are_kept_in_postgresql_the_same_way():
    import psycopg

    from pos.customers import PgCustomerNotes

    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS customer_note, schema_migrations")
    notes = PgCustomerNotes(DSN)
    try:
        assert notes.written() == {}
        notes.put(OMAR, "side door", by="Amy", at_ms=1)
        notes.put(NOVAK, "", by="Ben", at_ms=2)
        listed = {LINDA: "NO MSG", OMAR: "BROWN RICE", NOVAK: "NUT ALLERGY"}
        assert notes.fill(listed, by=BY, at_ms=9, apply=False) == {"written": 1, "same": 0, "kept": 2, "gone": 0}
        assert notes.get(LINDA) is None
        assert notes.fill(listed, by=BY, at_ms=9) == {"written": 1, "same": 0, "kept": 2, "gone": 0}
        assert notes.written() == {LINDA: ("NO MSG", BY), OMAR: ("side door", "Amy"), NOVAK: ("", "Ben")}
        assert notes.fill({LINDA: "NO MSG, NO EGG"}, by=BY, at_ms=10) == {"written": 1, "same": 0, "kept": 0, "gone": 0}
        assert notes.get(LINDA) == {"note": "NO MSG, NO EGG", "by": BY, "at_ms": 10}
        assert notes.fill({}, by=BY, at_ms=11) == {"written": 0, "same": 0, "kept": 0, "gone": 1}
        assert notes.written() == {LINDA: ("", BY), OMAR: ("side door", "Amy"), NOVAK: ("", "Ben")}
    finally:
        notes.close()
    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS customer_note, schema_migrations")
