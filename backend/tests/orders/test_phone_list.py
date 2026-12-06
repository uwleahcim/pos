"""A list of numbers while one is being typed (docs/customers.md, "A list of numbers while typing").

Wherever a screen asks for a guest's phone number, the hub says which of the numbers it knows the digits
typed so far could become, each with the name that guest is known by. The numbers are the guest list's: the
ones orders here carry, the customers from before this POS, the guests a manager typed in, and the numbers
that carry a tag. The hub does the matching and hands a screen a few lines.

Made-up people all of them, with numbers no phone company gives out (555 01xx)."""

from __future__ import annotations

import time
from datetime import date

import pytest

from pos import localtime
from pos.customers import customer_card, name_of
from pos.customers_before import Before, CustomersBefore
from pos.guest_details import NAME, GuestDetails
from pos.guest_tags import GuestTags
from pos.phone_list import LIST_MOST, LONGEST, TYPED_FROM, Known, PhoneBook, digits_typed, gather, matching
from pos.sync.oplog import OrderEntry

from ..conftest import server
from .test_day import DSN, EGGROLL, Hub, at

LINDA, OMAR, PRIYA, SAM, TESS = "7815550101", "7815550102", "7815550103", "7815550104", "7815550105"
NORA, OTTO, PIA = "7815550111", "7815550112", "3395550113"
UMA, VIC, WES = "7815550121", "7815550122", "7815550123"
LOCAL = "5550131"
"""A number kept with no area code, as a walk-in gave it."""

AMY = "s1"


def signed(h: Hub, staff_id: str = AMY) -> dict[str, str]:
    """The header of a screen that person signed in on."""
    person = h.c.app.state.staff.get(staff_id)
    token, _ = h.c.app.state.tokens.issue(person.staff_id, person.name, person.role, scope="staff")
    return {"authorization": f"Bearer {token}"}


def hub(now: int = at(21)) -> Hub:
    """A hub whose book of numbers is read at every asking, so a test sees what it just wrote."""
    h = Hub(now=now)
    h.c.app.state.phone_book = PhoneBook(every=0)
    return h


def asked(h: Hub, typed: str, headers: dict[str, str] | None = None):
    return h.c.post("/customers/match", json={"typed": typed}, headers=signed(h) if headers is None else headers)


def answer(h: Hub, typed: str) -> dict:
    got = asked(h, typed)
    assert got.status_code == 200, got.text
    return got.json()


def lines(h: Hub, typed: str) -> list[tuple[str, str]]:
    """The list for these digits: each number and the name beside it."""
    return [(one["phone"], one["name"]) for one in answer(h, typed)["matches"]]


def to_go(h: Hub, order_id: str, when: int, phone: str, name: str) -> None:
    h.to_go(order_id, when, name=name, phone=phone)
    h.ring(order_id, "L1", EGGROLL, when + 60_000)


def evening() -> Hub:
    """Three to-go orders of an afternoon: Linda's at four, Omar's at five, and Linda's again at six."""
    h = hub()
    to_go(h, "o1", at(16), LINDA, "Linda")
    to_go(h, "o2", at(17), OMAR, "Omar Haddad")
    to_go(h, "o3", at(18), "(781) 555-0101", "Linda Park")
    return h


def known(*phones: str) -> list[Known]:
    """A book of these numbers, the first heard of last."""
    return [Known(phone, seen_ms=1000 - n) for n, phone in enumerate(phones)]


def found(typed: str, *phones: str, most: int = LIST_MOST) -> list[str]:
    return [one.phone for one in matching(typed, known(*phones), most=most)]


# --- which numbers fit what was typed ----------------------------------------------------------------------


def test_the_digits_are_what_counts_however_they_were_typed():
    assert digits_typed("(781) 555-01") == "78155501"
    assert digits_typed("+1 781.555 0101") == "17815550101"
    assert (digits_typed(""), digits_typed(None), digits_typed("call me")) == ("", "", "")


def test_the_numbers_that_begin_the_way_the_typing_does_are_listed_as_the_book_has_them():
    assert found("781555", LINDA, PIA, OMAR) == [LINDA, OMAR]
    assert found("(781) 555-010", NORA, LINDA, OMAR) == [LINDA, OMAR]
    assert found("339", LINDA, PIA) == [PIA]
    assert found("617", LINDA, PIA) == []


def test_a_list_takes_three_digits_and_no_more_than_a_number_has():
    assert TYPED_FROM == 3
    assert found("78", LINDA) == []
    assert found("781", LINDA) == [LINDA]
    assert found(LINDA, LINDA) == [LINDA]
    assert found("1" * (LONGEST + 1), LINDA) == []


def test_the_number_itself_comes_first_whoever_was_heard_of_last():
    # a walk-in's number of seven digits is the beginning of nobody's here, but it is a number of its own
    assert found("5550131", "5550131999", LOCAL) == [LOCAL, "5550131999"]
    assert found(OMAR, LINDA, OMAR) == [OMAR]


def test_the_one_a_number_is_dialled_with_counts_for_nothing():
    assert found("1781555", LINDA, PIA) == [LINDA]
    assert found("1 (781) 555-0101", OMAR, LINDA) == [LINDA]
    # but a number that does begin with a 1 is found by it
    assert found("1781", "1781999", LINDA) == ["1781999", LINDA]
    assert found("178", "1781999", LINDA) == ["1781999"]  # three digits: the 1 is still a digit of them


def test_a_number_typed_with_no_area_code_finds_the_ones_that_go_on_that_way_after_theirs():
    # after the ones that begin with it
    assert found("555", PIA, "5551234567", LINDA) == ["5551234567", PIA, LINDA]
    assert found("5550113", LINDA, PIA) == [PIA]
    assert found("555-0101", LINDA, OMAR) == [LINDA]
    # eight digits are more than a number has after its area code
    assert found("55501011", LINDA) == []
    # and a number kept with no area code has none to leave out
    assert found("550", LOCAL) == []


def test_a_list_is_never_longer_than_it_may_be_and_keeps_the_best_of_each_kind():
    many = [f"78155502{n:02d}" for n in range(30)]
    assert found("781555", *many) == many[:LIST_MOST]
    assert LIST_MOST == 6
    # the number itself is never crowded out by the ones that begin like it
    assert found("5550131", *[f"5550131{n:03d}" for n in range(9)], LOCAL)[0] == LOCAL
    # nor are the ones that begin with it by the ones that only go on that way
    local = [f"78155501{n:02d}" for n in range(9)]
    assert found("555", *local, "5559990000", most=3) == ["5559990000", *local[:2]]


# --- which numbers the hub knows ---------------------------------------------------------------------------


class Orders:
    """The index of a hub's orders, as far as the book reads it."""

    def __init__(self, *entries: OrderEntry) -> None:
        self.entries = list(entries)
        self.read = 0

    def with_phone(self) -> list[OrderEntry]:
        self.read += 1
        return [entry for entry in self.entries if entry.phone]


def entry(order_id: str, phone: str, first_ms: int | None = 1000, status: str = "open") -> OrderEntry:
    return OrderEntry(order_id, status, first_ms, first_ms, 1, "tip", phone)


def test_a_number_is_known_by_its_orders_whoever_ordered_last_first():
    book = gather(
        Orders(
            entry("o1", LINDA, 1000),
            entry("o2", OMAR, 3000),
            entry("o3", LINDA, 2000, status="closed"),
            entry("o4", PRIYA, 9000, status="void"),  # a voided order says nothing of its number
            entry("o5", "12", 9000),  # an extension typed as the number
            entry("o6", "7" * 16, 9000),  # no number
            entry("o7", SAM, None),  # nothing was ever written on it
            entry("o8", "", 9000),
        )
    )
    assert book == [Known(OMAR, 3000, 1, here=True), Known(LINDA, 2000, 2, here=True)]


def test_the_customers_from_before_are_known_by_the_day_the_list_last_has_them_on():
    before = CustomersBefore()
    before.replace(
        [
            Before(NORA, "Nora Quist", orders=38, first_day=date(2012, 3, 9), last_day=date(2026, 10, 12)),
            Before(OTTO, "", orders=4, last_day=date(2026, 10, 30)),
            Before(PIA, "Pia Lund"),  # the list has her name and nothing else
            Before(LINDA, "Linda P.", orders=118, last_day=date(2026, 11, 3)),
            Before("12", "Nobody"),
        ],
        at_ms=5,
    )
    book = gather(Orders(entry("o1", LINDA, localtime.noon_ms(date(2026, 11, 10)))), before)
    assert book == [
        # an order here is newer than the list's last day, and the orders are counted together
        Known(LINDA, localtime.noon_ms(date(2026, 11, 10)), 119, here=True, older="Linda P."),
        Known(OTTO, localtime.noon_ms(date(2026, 10, 30)), 4),
        Known(NORA, localtime.noon_ms(date(2026, 10, 12)), 38, older="Nora Quist"),
        Known(PIA, 0, 0, older="Pia Lund"),
    ]


def test_a_guest_typed_in_by_hand_and_a_number_that_carries_a_tag_are_known_too():
    details, tags = GuestDetails(), GuestTags()
    details.put(UMA, {"name": "Uma Voss"}, by="Mike", at_ms=7000)
    details.put(VIC, {"name": ""}, by="Mike", at_ms=8000)  # a box that was emptied says nothing of anybody
    tags.put(WES, ["VIP"], by="Mike", at_ms=9000, name="Wes Tran")
    tags.put(SAM, [], by="Mike", at_ms=9000)  # a tag that was taken off again
    book = gather(Orders(), None, details, tags)
    assert book == [Known(UMA, 7000), Known(WES, 0, tagged="Wes Tran")]


def test_the_book_is_read_again_only_when_it_is_old():
    clock = [100.0]
    orders = Orders(entry("o1", LINDA))
    book = PhoneBook(every=30, ticks=lambda: clock[0])
    assert [one.phone for one in book.listed(orders)] == [LINDA]
    orders.entries.append(entry("o2", OMAR, 2000))
    clock[0] += 29
    assert [one.phone for one in book.listed(orders)] == [LINDA] and orders.read == 1
    clock[0] += 1
    assert [one.phone for one in book.listed(orders)] == [OMAR, LINDA] and orders.read == 2


def test_while_the_book_is_being_read_another_asking_is_handed_it_as_it_was():
    book = PhoneBook(every=0)
    seen: list[list[str]] = []

    class Slow(Orders):
        def with_phone(self) -> list[OrderEntry]:
            # somebody else asks while this reading is under way
            seen.append([one.phone for one in book.listed(Orders(entry("x", OMAR)))])
            return super().with_phone()

    assert [one.phone for one in book.listed(Slow(entry("o1", LINDA)))] == [LINDA]
    assert seen == [[]]  # the book as it was: nothing yet, and no second reading under the first


# --- on the wire -------------------------------------------------------------------------------------------


def test_typing_lists_the_numbers_with_the_names_whoever_ordered_last_first():
    h = evening()
    assert lines(h, "781") == [(LINDA, "Linda Park"), (OMAR, "Omar Haddad")]
    assert lines(h, "781-555-0102") == [(OMAR, "Omar Haddad")]
    assert lines(h, "555 01") == [(LINDA, "Linda Park"), (OMAR, "Omar Haddad")]  # with no area code
    assert lines(h, "617") == []
    told = answer(h, "(781) 5")
    assert (told["typed"], told["from"], told["most"]) == ("7815", TYPED_FROM, LIST_MOST)


def test_fewer_than_three_digits_get_no_list_and_what_is_no_number_is_refused():
    h = evening()
    assert lines(h, "78") == [] and lines(h, "") == [] and lines(h, "Linda") == []
    assert asked(h, "7" * 41).status_code == 422
    assert h.c.post("/customers/match", json={}, headers=signed(h)).status_code == 422


def test_the_list_is_only_for_a_screen_somebody_signed_in_on():
    h = evening()
    nobody = asked(h, "781", headers={})
    assert (nobody.status_code, nobody.json()["detail"]["error"]) == (401, "signed_out")
    forged = asked(h, "781", headers={"authorization": "Bearer nonsense"})
    assert (forged.status_code, forged.json()["detail"]["error"]) == (401, "signed_out")
    # the back office's session is somebody signed in too
    assert asked(h, "781", headers=h.manager()).status_code == 200


def test_a_voided_order_and_a_short_number_list_nobody():
    h = hub()
    to_go(h, "o1", at(16), PRIYA, "Priya")
    h.op("o1", "void_order", at(16, 30), reason="rung-in-wrong")
    to_go(h, "o2", at(17), "781", "An extension")
    assert lines(h, "781") == []


def test_everybody_of_the_guest_list_is_listed_each_by_the_name_they_are_known_by():
    h = evening()
    state = h.c.app.state
    state.customers_before.replace(
        [
            Before(NORA, "Nora Quist", orders=38, last_day=date(2026, 10, 12)),
            Before(OTTO, "", orders=4, last_day=date(2026, 10, 30)),
            Before(OMAR, "O. Haddad", orders=9, last_day=date(2026, 1, 5)),
        ],
        at_ms=5,
    )
    state.guest_details.put(UMA, {"name": "Uma Voss"}, by="Mike", at_ms=at(12))
    state.guest_details.put(LINDA, {"name": "Linda Park-Chen"}, by="Mike", at_ms=at(19))
    state.guest_tags.put(WES, ["VIP"], by="Mike", at_ms=at(12), name="Wes Tran")
    assert lines(h, "781 555 01") == [
        (LINDA, "Linda Park-Chen"),  # what a manager typed stands over her orders
        (OMAR, "Omar Haddad"),  # an order here is newer than the list from before
        (UMA, "Uma Voss"),  # typed in at noon: never ordered
        (OTTO, ""),  # the list has no name for him: the number alone
        (NORA, "Nora Quist"),
        (WES, "Wes Tran"),  # nobody knows when: last
    ]
    # six lines at most: with one more guest the last one is not listed until more is typed
    to_go(h, "o9", at(20), SAM, "Sam")
    assert [phone for phone, _ in lines(h, "781 555 01")] == [SAM, LINDA, OMAR, UMA, OTTO, NORA]
    assert lines(h, "781 555 012") == [(UMA, "Uma Voss"), (WES, "Wes Tran")]


def test_a_line_is_called_what_the_customers_card_calls_that_number():
    """`name_of` is the short way to what `customer_card` says: every way a number comes by a name, and by
    none."""
    h = hub()
    state = h.c.app.state
    to_go(h, "a1", at(10), LINDA, "Linda")
    to_go(h, "a2", at(11), LINDA, "")  # her newest order has no name: the one before it names her
    # a bar tab's name is what the bar calls the tab: it names its number only for want of another
    h.op("b1", "create", at(10), tab=True, customer_name="Blue jacket", order_type="dine_in", phone=OMAR)
    h.op("b2", "create", at(11), tab=True, customer_name="Red hat", order_type="dine_in", phone=PRIYA)
    to_go(h, "b3", at(9), PRIYA, "Priya Nair")
    # six orders with no name and then one with: more than are opened at a time
    to_go(h, "c0", at(8), SAM, "Sam Reyes")
    for n in range(1, 7):
        to_go(h, f"c{n}", at(8, n), SAM, "")
    to_go(h, "d1", at(9), TESS, "Tess")
    h.op("d1", "void_order", at(9, 30), reason="rung-in-wrong")  # her only order was voided
    to_go(h, "e1", at(9), NORA, "Nora")
    to_go(h, "e2", at(9), OTTO, "Otto")
    to_go(h, "e3", at(9), VIC, "Vic")
    to_go(h, "e4", at(14), VIC, "Victor")
    state.customers_before.replace(
        [Before(NORA, "Nora Quist"), Before(PIA, "Pia Lund"), Before(TESS, "Tess Wong"), Before(WES, "")], at_ms=5
    )
    state.guest_details.put(OTTO, {"name": "Otto Berg"}, by="Mike", at_ms=at(12))  # typed: it stands
    state.guest_details.put(VIC, {"name": ""}, by="Mike", at_ms=at(12))  # emptied: only an order since names him
    state.guest_details.put(PIA, {"name": ""}, by="Mike", at_ms=at(12))  # emptied: the old list is not heard
    state.guest_details.put(UMA, {"email": "uma@example.com"}, by="Mike", at_ms=at(12))  # no name typed
    state.guest_tags.put(WES, ["VIP"], by="Mike", at_ms=at(12), name="Wes Tran")
    state.guest_tags.put(UMA, ["VIP"], by="Mike", at_ms=at(12), name="Uma V.")
    state.guest_tags.put(PIA, ["VIP"], by="Mike", at_ms=at(12), name="Pia L.")  # emptied: nor is the tag's
    state.guest_tags.put(LINDA, ["VIP"], by="Mike", at_ms=at(12), name="L. Park")  # her order names her

    book = {
        one.phone: one
        for one in state.phone_book.listed(h.store, state.customers_before, state.guest_details, state.guest_tags)
    }
    short = {
        phone: name_of(h.store, phone, older=one.older, tagged=one.tagged, details=state.guest_details)
        for phone, one in book.items()
    }
    assert short == {
        LINDA: "Linda",
        OMAR: "Blue jacket",
        PRIYA: "Priya Nair",
        SAM: "Sam Reyes",
        TESS: "Tess Wong",
        NORA: "Nora",
        OTTO: "Otto Berg",
        VIC: "Victor",
        PIA: "",
        UMA: "Uma V.",
        WES: "Wes Tran",
    }
    for phone, name in short.items():
        long = customer_card(
            h.store,
            state.customers,
            phone,
            total=lambda _: "0.00",
            tags=state.guest_tags,
            before=state.customers_before,
            details=state.guest_details,
        )
        assert long["name"] == name, phone
        # and it is what a line of the list says
        assert (phone, name) in lines(h, phone)


def test_a_number_tagged_by_a_name_is_called_by_it_where_nothing_else_names_it():
    """A guest tagged from their reservation never ordered: the name they booked under is the only one the
    restaurant has, and the form that takes their first order starts with it."""
    h = hub()
    state = h.c.app.state
    state.guest_tags.put(WES, ["VIP"], by="Mike", at_ms=at(12), name="Wes Tran")

    def card(phone: str) -> dict:
        return h.c.get("/customers/lookup", params={"phone": phone}, headers=server(h.c)).json()

    assert (card(WES)["known"], card(WES)["name"]) == (True, "Wes Tran")
    # an order of theirs names them from then on
    to_go(h, "o1", at(16), WES, "Wesley")
    assert card(WES)["name"] == "Wesley"
    # and a manager who emptied the name's box said that nothing known until then names them
    state.guest_tags.put(UMA, ["VIP"], by="Mike", at_ms=at(12), name="Uma V.")
    state.guest_details.put(UMA, {NAME: ""}, by="Mike", at_ms=at(13))
    assert card(UMA)["name"] == ""
    # a number that carries no tag any more keeps no name
    state.guest_tags.put(VIC, ["VIP"], by="Mike", at_ms=at(12), name="Vic")
    state.guest_tags.put(VIC, [], by="Mike", at_ms=at(13))
    assert (card(VIC)["known"], card(VIC)["name"]) == (False, "")


def test_a_name_just_put_right_is_on_the_list_at_once_though_the_book_is_not_read_again():
    h = evening()
    h.c.app.state.phone_book = PhoneBook(every=3600)
    assert lines(h, "781 555 0102") == [(OMAR, "Omar Haddad")]
    to_go(h, "o4", at(19), OMAR, "Omar H.")  # his next order says his name another way
    to_go(h, "o5", at(19), SAM, "Sam")  # and somebody orders for the first time
    assert lines(h, "781 555 010") == [(LINDA, "Linda Park"), (OMAR, "Omar H.")]  # Sam at the next reading


def test_a_form_is_never_failed_for_want_of_a_list():
    h = evening()

    class Broken:
        def listed(self, *_stores: object) -> list[Known]:
            raise RuntimeError("the database is away")

    h.c.app.state.phone_book = Broken()
    assert lines(h, "781") == []


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_the_list_is_read_from_postgresql_as_from_memory():
    import psycopg

    from pos import migrations
    from pos.customers_before import PgCustomersBefore
    from pos.guest_details import PgGuestDetails
    from pos.guest_tags import PgGuestTags

    migrations.migrate(DSN)  # whatever an earlier test left of the tables
    h = Hub(now=at(21), postgres=DSN)
    state = h.c.app.state
    state.phone_book = PhoneBook(every=0)
    held = [PgCustomersBefore(DSN), PgGuestDetails(DSN), PgGuestTags(DSN)]
    state.customers_before, state.guest_details, state.guest_tags = held
    # the orders of earlier runs stay in this database: numbers of this run alone
    run = f"{int(time.time() * 1000) % 100_000:05d}"
    linda, omar, wes = f"78155{run}", f"33955{run}", f"61755{run}"
    try:
        to_go(h, f"pg-{run}-1", at(16), linda, "Linda Park")
        to_go(h, f"pg-{run}-2", at(17), linda, "")
        state.customers_before.replace([Before(omar, "Omar Haddad", orders=3, last_day=date(2026, 10, 1))], at_ms=5)
        state.guest_details.put(omar, {"email": "omar@example.com"}, by="Mike", at_ms=at(12))
        state.guest_tags.put(wes, ["VIP"], by="Mike", at_ms=at(12), name="Wes Tran")
        assert lines(h, linda) == [(linda, "Linda Park")]
        assert lines(h, f"55{run}") == [(linda, "Linda Park"), (omar, "Omar Haddad"), (wes, "Wes Tran")]
        state.guest_details.put(linda, {"name": "Linda Park-Chen"}, by="Mike", at_ms=at(19))
        assert lines(h, linda[:9]) == [(linda, "Linda Park-Chen")]
    finally:
        for store in held:
            store.close()
        with psycopg.connect(DSN) as conn:
            conn.execute("DELETE FROM customer_before WHERE phone = %s", (omar,))
            conn.execute("DELETE FROM guest_detail WHERE phone = ANY(%s)", ([linda, omar],))
            conn.execute("DELETE FROM guest_tag WHERE phone = %s", (wes,))
