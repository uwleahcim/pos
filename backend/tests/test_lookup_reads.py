"""What a list of numbers and a list of addresses read of the orders (docs/customers.md, "What the two
lists read of the orders").

Both lists are built from the orders that carry a customer's number. They used to read every such order
ever taken, each time a book was read again: every half minute for the numbers, every minute for the
addresses, in the request of whoever was typing. Now the book of numbers asks the store for each number's
count and newest order (`numbers`), and the book of addresses for the orders of its own 400 days
(`with_phone(since_ms=)`).

Nothing a screen is told may differ for it. So every test here builds each answer both ways, the old way
(written out in this file, from every order with a number) and the new one, on the same orders, on both
stores, while orders change, are voided and lose their number.

Made-up people all of them, with numbers no phone company gives out (555 01xx)."""

from __future__ import annotations

import os

import pytest

from pos.addresses import LOOK_BACK_DAYS, AddressBook, _went_to
from pos.maps import plain_address
from pos.phone_list import Known, _is_number, gather
from pos.sync.oplog import Carries, Op, OpStore, OrderEntry, numbers_of

from .conftest import T0, make_op

DSN = os.environ.get("POS_TEST_DATABASE_URL")
DAY = 86_400_000
NOW = T0 + 3_600_000  # the stores' clock: an hour after the newest order was opened

LINDA, OMAR, PRIYA, SAM = "7815550101", "7815550102", "7815550103", "7815550104"
ELM, ELMWOOD, OAK, BIRCH = "12 Elm St, Winchester", "120 Elmwood Ave, Woburn", "4 Oak Rd, Woburn", "9 Birch Ln"
EDGE = NOW - LOOK_BACK_DAYS * DAY
"""The oldest moment the book of addresses still reads."""


def _postgres():
    import psycopg

    from pos.sync.pgstore import PgOpStore

    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, schema_migrations")
    return PgOpStore(DSN, physical=lambda: NOW)


@pytest.fixture(params=["memory", "postgres"])
def store(request):
    if request.param == "memory":
        yield OpStore(physical=lambda: NOW)
        return
    if not DSN:
        pytest.skip("set POS_TEST_DATABASE_URL to run against PostgreSQL")
    pg = _postgres()
    yield pg
    pg.close()


@pytest.fixture
def pair():
    """The same restaurant twice: once in memory, once in PostgreSQL."""
    if not DSN:
        pytest.skip("set POS_TEST_DATABASE_URL to run against PostgreSQL")
    pg = _postgres()
    yield OpStore(physical=lambda: NOW), pg
    pg.close()


def brought(order_id: str, at: int, phone: str, address: str, **more) -> Op:
    """A phone order that is brought to that address, opened `at` ms after T0."""
    fields = {"order_type": "takeout", "channel": "phone", "phone": phone, "handover": "delivery", "address": address}
    return make_op("create", order_id, at=at, **fields, **more)


def afternoon() -> list[Op]:
    """Orders of every sort the books meet."""
    return [
        brought("d1", -3_000, LINDA, ELM),
        brought("d2", -2_000, OMAR, ELMWOOD),
        make_op("create", "t1", at=-1_500, table="4", order_type="dine_in"),  # no number
        brought("d3", -1_000, "(781) 555-0101", OAK),  # Linda's, as somebody typed it
        make_op("create", "p1", at=-500, order_type="takeout", phone=PRIYA),  # fetched, not brought
        make_op("create", "x1", at=-400, order_type="takeout", phone="12"),  # an extension typed as the number
        brought("old", -30 * DAY, SAM, BIRCH),  # a month ago
        brought("in", EDGE - T0, OMAR, "1 Edge Way"),  # opened at the very moment the year and a month begin
        brought("out", EDGE - T0 - 1, SAM, "2 Past Way"),  # and one a millisecond too old for the addresses
        brought("ages", -900 * DAY, LINDA, "3 Long Ago Rd"),  # a number is known however old its order
    ]


def changes() -> list[list[Op]]:
    """What happens to them afterwards, a step at a time."""
    return [
        [make_op("set_field", "d1", at=10, phone=OMAR)],  # the number was Omar's all along
        [make_op("void_order", "d2", at=20, reason="hoax")],  # a voided order says nothing
        [make_op("set_field", "d3", at=30, phone="")],  # an order loses its number
        [make_op("set_field", "t1", at=40, phone=PRIYA, handover="delivery", address=OAK)],  # and one gains one
        [make_op("set_field", "d1", at=50, address="14 Elm St, Winchester")],  # brought somewhere else
        [make_op("close", "p1", at=60), make_op("void_order", "ages", at=61, reason="test")],
        [make_op("set_field", "old", at=70, phone="55")],  # what is left is no customer's number
        [brought("new", 80, SAM, ELM.upper())],  # another spelling of an address the book has
    ]


# --- the old way, written out: what every answer is held against ---------------------------------------------


def book_the_old_way(store) -> list[Known]:
    """The numbers the orders say, as `gather` read them before: from every order with a number."""
    seen: dict[str, int] = {}
    orders: dict[str, int] = {}
    for entry in store.with_phone():
        if entry.status == "void" or entry.first_ms is None or not _is_number(entry.phone):
            continue
        orders[entry.phone] = orders.get(entry.phone, 0) + 1
        seen[entry.phone] = max(seen.get(entry.phone, 0), entry.first_ms)
    book = [Known(phone, seen_ms=at, orders=orders[phone], here=True) for phone, at in seen.items()]
    return sorted(book, key=lambda one: (-one.seen_ms, -one.orders, one.phone))


def window_the_old_way(store, since: int) -> list[OrderEntry]:
    """The orders the book of addresses read, cut in the hub as it was before."""
    return [e for e in store.with_phone() if e.first_ms is not None and e.first_ms >= since]


def addresses_the_old_way(store, now_ms: int) -> list[str]:
    """Where the deliveries of the year and a month went, reckoned straight from every order with a number."""
    newest: dict[str, tuple[int, str]] = {}
    for entry in window_the_old_way(store, now_ms - LOOK_BACK_DAYS * DAY):
        went = None if entry.status == "void" else _went_to(store.view(entry.order_id))
        if went is not None and (plain_address(went[0]) not in newest or newest[plain_address(went[0])][0] < went[1]):
            newest[plain_address(went[0])] = (went[1], went[0])
    return [address for _, address in sorted(newest.values(), reverse=True)]


def read_now(store) -> tuple[list[Known], list[str]]:
    """Both books, read afresh the new way."""
    return gather(store), AddressBook(every=0.0, budget=60.0).listed(store, now_ms=NOW)


# --- the same answers, both ways, on both stores -------------------------------------------------------------


def test_both_books_say_what_they_said_before_while_orders_change_are_voided_and_lose_their_number(store):
    store.append(afternoon())
    numbers, addresses = read_now(store)
    assert numbers == book_the_old_way(store) and addresses == addresses_the_old_way(store, NOW)
    # (the test is about something: every sort of order is in what was compared)
    assert [(one.phone, one.orders) for one in numbers] == [(PRIYA, 1), (LINDA, 3), (OMAR, 2), (SAM, 2)]
    assert addresses == [OAK, ELMWOOD, ELM, BIRCH, "1 Edge Way"]
    held = AddressBook(every=0.0, budget=60.0)  # a book that stands while the orders change under it
    for step in changes():
        store.append(step)
        numbers, addresses = read_now(store)
        assert numbers == book_the_old_way(store)
        assert addresses == addresses_the_old_way(store, NOW) == held.listed(store, now_ms=NOW)
    assert [(one.phone, one.orders) for one in numbers] == [(SAM, 2), (PRIYA, 2), (OMAR, 2)]
    # (a table's check is no delivery whatever it carries, so Oak Road went with the number of the order it was on)
    assert addresses == [ELM.upper(), "14 Elm St, Winchester", BIRCH, "1 Edge Way"]


def test_the_two_stores_answer_alike_at_every_step(pair):
    memory, postgres = pair
    for step in [afternoon(), *changes()]:
        memory.append(step)
        postgres.append(step)
        assert postgres.numbers() == memory.numbers() == numbers_of(memory.with_phone())
        for since in (None, EDGE, EDGE + 1, T0 - 1_000, T0 + 80, T0 + 81):
            assert postgres.with_phone(since_ms=since) == memory.with_phone(since_ms=since)
        assert read_now(postgres) == read_now(memory)
    assert memory.numbers() == [
        Carries("12", 1, T0 - 400),
        Carries("55", 1, T0 - 30 * DAY),
        Carries(OMAR, 2, T0 - 3_000),
        Carries(PRIYA, 2, T0 - 500),
        Carries(SAM, 2, T0 + 80),
    ]


def test_the_orders_since_a_moment_are_the_ones_the_hub_used_to_cut_out_itself(store):
    store.append(afternoon())
    for step in [[], *changes()]:
        store.append(step)
        for since in (EDGE - 1, EDGE, EDGE + 1, T0 - 30 * DAY, T0 - 1_000, T0 - 999, T0 + 80, T0 + 81):
            assert store.with_phone(since_ms=since) == window_the_old_way(store, since)
    assert store.with_phone(since_ms=None) == store.with_phone()  # asked for no moment, every one as before
    # an order opened at the very moment asked for is one of them, and one a millisecond older is not
    # (by order id, as ever; the voided one is still an order with a number, and the one that lost its is not)
    assert [e.order_id for e in store.with_phone(since_ms=EDGE)] == ["d1", "d2", "in", "new", "old", "p1", "t1", "x1"]
    assert [e.order_id for e in store.with_phone(since_ms=EDGE - 1)][5] == "out"


def test_what_the_orders_say_of_each_number(store):
    store.append(afternoon())
    assert store.numbers() == [
        # (the extension is a number an order carries: whether it can be a guest's is the book's to say)
        Carries("12", 1, T0 - 400),
        Carries(LINDA, 3, T0 - 1_000),  # however it was typed, and however old: three orders, the newest counts
        Carries(OMAR, 2, T0 - 2_000),
        Carries(PRIYA, 1, T0 - 500),
        Carries(SAM, 2, T0 - 30 * DAY),
    ]
    store.append([make_op("void_order", "d3", at=5, reason="hoax")])
    assert store.numbers()[1] == Carries(LINDA, 2, T0 - 3_000)  # the voided one is not counted, nor the newest
    for order_id in ("d1", "ages"):
        store.append([make_op("void_order", order_id, at=6, reason="hoax")])
    assert LINDA not in [one.phone for one in store.numbers()]  # all of them voided: nothing is said of her


def test_an_order_nothing_was_ever_written_on_says_nothing_of_its_number():
    entries = [
        OrderEntry("o1", "open", None, None, 1, "tip", LINDA),
        OrderEntry("o2", "closed", 2000, 2000, 2, "tip", OMAR),
        OrderEntry("o3", "open", 3000, 3000, 3, "tip", OMAR),
        OrderEntry("o4", "void", 9000, 9000, 4, "tip", OMAR),
        OrderEntry("o5", "open", 1000, 1000, 5, "tip", ""),
    ]
    assert numbers_of(entries) == [Carries(OMAR, 2, 3000)]


def test_an_order_stamped_before_any_clock_began_is_heard_of_as_it_was_before():
    class Held:
        entries = [OrderEntry("o1", "open", -5, -5, 1, "tip", LINDA)]

        def with_phone(self) -> list[OrderEntry]:
            return self.entries

        def numbers(self) -> list[Carries]:
            return numbers_of(self.entries)

    assert gather(Held()) == book_the_old_way(Held()) == [Known(LINDA, 0, 1, here=True)]


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_postgres_leaves_out_an_order_nothing_was_ever_written_on():
    import psycopg

    pg = _postgres()
    try:
        pg.append(afternoon())
        with psycopg.connect(DSN) as conn:  # the index's row of such an order, as `OrderEntry.of` writes it
            conn.execute("UPDATE orders SET first_ms = NULL, last_ms = NULL WHERE order_id = 'p1'")
        assert PRIYA not in [one.phone for one in pg.numbers()]
        assert pg.numbers() == numbers_of(pg.with_phone())
        assert "p1" not in [e.order_id for e in pg.with_phone(since_ms=0)]
        assert "p1" in [e.order_id for e in pg.with_phone()]
    finally:
        pg.close()


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_a_standby_whose_primary_has_no_index_yet_answers_from_the_log_all_the_same(monkeypatch):
    import psycopg

    pg = _postgres()
    try:
        memory = OpStore(physical=lambda: NOW)
        for one in (pg, memory):
            one.append(afternoon())
            one.append(changes()[1])
        with psycopg.connect(DSN) as conn:  # as a build without the index left it
            conn.execute("DROP TABLE orders, schema_migrations")
        monkeypatch.setattr(pg, "_ensure_index", lambda: False)  # and it is not this hub's to make: a standby

        def as_read(entries: list[OrderEntry]) -> list[tuple]:
            return [(e.order_id, e.status, e.first_ms, e.phone) for e in entries]

        assert pg.numbers() == memory.numbers()
        for since in (None, EDGE, T0 - 1_000):
            assert as_read(pg.with_phone(since_ms=since)) == as_read(memory.with_phone(since_ms=since))
    finally:
        pg.close()
        with psycopg.connect(DSN) as conn:
            conn.execute("DROP TABLE IF EXISTS ops, orders, schema_migrations")


# --- what is read ------------------------------------------------------------------------------------------


class Watched:
    """A store that notes what the books ask it."""

    def __init__(self, store) -> None:
        self._store = store
        self.asked: list[tuple[str, int | None]] = []

    def numbers(self) -> list[Carries]:
        self.asked.append(("numbers", None))
        return self._store.numbers()

    def with_phone(self, since_ms: int | None = None) -> list[OrderEntry]:
        self.asked.append(("with_phone", since_ms))
        return self._store.with_phone(since_ms=since_ms)

    def views(self, entries):
        return self._store.views(entries)


def test_the_book_of_numbers_asks_for_no_order_and_the_book_of_addresses_for_its_own_days_only(store):
    store.append(afternoon())
    watched = Watched(store)
    gather(watched)
    assert watched.asked == [("numbers", None)]  # one line for each number, and no order
    watched.asked.clear()
    AddressBook(every=0.0).listed(watched, now_ms=NOW)
    assert watched.asked == [("with_phone", NOW - LOOK_BACK_DAYS * DAY)]
    watched.asked.clear()
    AddressBook(every=0.0, days=30).listed(watched, now_ms=NOW + DAY)  # the book's own days, from the asking's now
    assert watched.asked == [("with_phone", NOW + DAY - 30 * DAY)]


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_postgres_hands_the_hub_the_rows_asked_for_and_no_others(monkeypatch):
    """The cut and the count are the database's work: the hub is not handed every order to do them itself."""
    from pos.sync import pgstore

    pg = _postgres()
    try:
        pg.append(afternoon())
        made: list[str] = []
        entry_of = pgstore.OrderEntry

        def noted(*row):
            made.append(row[0])
            return entry_of(*row)

        monkeypatch.setattr(pgstore, "OrderEntry", noted)
        assert [one.phone for one in pg.numbers()] == ["12", LINDA, OMAR, PRIYA, SAM] and made == []
        pg.with_phone(since_ms=T0 - 1_000)
        assert made == ["d3", "p1", "x1"]
    finally:
        pg.close()
