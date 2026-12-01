"""Audit of 2026-11-29, 4.3: the map services, asked in a way a hub can keep up for months.

The day's most started over at midnight in London (seven or eight in the evening here, in the middle of
dinner) and with every restart of the hub; every asking started a thread of its own, however many were
already waiting on a service that hangs; no connection to a service was ever closed, and every new key added
another filter to the log's."""

from __future__ import annotations

import logging
import os
import threading
from datetime import datetime
from decimal import Decimal

import httpx
import pytest

from pos import localtime
from pos.addresses import Asked, Azure, Mapbox, PgAsked, Places, Suggester, Suggestion
from pos.maps import ASKING_MOST, Geocodio, Google, LookupFailed, Lookups, Trip
from pos.online.gloriafood import GloriaFood
from pos.online.service import OnlineOrders
from pos.roads import AzureRoads, MapboxRoads
from pos.shipday.board import ShipdayBoard
from pos.shipday.client import Shipday

DSN = os.environ.get("POS_TEST_DATABASE_URL")
HOME, ELM = "1 Main St, Winchester, MA", "12 Elm St, Winchester, MA"


def local(day: int, hour: int, minute: int = 0) -> float:
    """A time on the restaurant's own clock in November 2026, in seconds."""
    return datetime(2026, 11, day, hour, minute, tzinfo=localtime.zone()).timestamp()


class Atlas:
    """A map service that knows every address, and counts what it was asked."""

    name = "atlas"

    def __init__(self) -> None:
        self.asked = 0
        self.closed = 0

    def trip(self, origin: str, destination: str) -> Trip:
        self.asked += 1
        return Trip(Decimal("3.2"), 9)

    def drive_now(self, origin: str, destination: str) -> int:
        self.asked += 1
        return 11

    def close(self) -> None:
        self.closed += 1


class Hangs(Atlas):
    """One that does not come back until it is let go."""

    def __init__(self) -> None:
        super().__init__()
        self.let_go = threading.Event()
        self._lock = threading.Lock()

    def trip(self, origin: str, destination: str) -> Trip:
        with self._lock:
            self.asked += 1
        self.let_go.wait(10)
        return Trip(Decimal("3.2"), 9)

    def drive_now(self, origin: str, destination: str) -> int:
        self.trip(origin, destination)
        return 11


class Lister:
    """A service that lists addresses, and counts what it was asked."""

    name = "google"
    locates = locate_counts = wholes = 0

    def __init__(self, hangs: bool = False) -> None:
        self.asked = 0
        self.closed = 0
        self.let_go = threading.Event()
        self._hangs = hangs
        self._lock = threading.Lock()

    def suggest(self, typed: str, near=None, reach: float = 0) -> list[Suggestion]:
        with self._lock:
            self.asked += 1
        if self._hangs:
            self.let_go.wait(10)
        return []

    def close(self) -> None:
        self.closed += 1


def failed(lookups: Lookups, address: str = ELM) -> str | None:
    try:
        lookups.trip(HOME, address)
    except LookupFailed as err:
        return err.reason
    return None


def started(prefix: str, before: set[threading.Thread]) -> list[threading.Thread]:
    """The threads of this kind that began since `before` was taken. Never the kind alone: the lookups of
    other tests leave threads of the same name behind, for as long as their owners are not swept away."""
    return [thread for thread in threading.enumerate() if thread not in before and thread.name.startswith(prefix)]


# --- the day is the restaurant's ----------------------------------------------------------------------------------


def test_the_days_most_starts_over_at_the_restaurants_midnight():
    now = [local(16, 18, 30)]  # half past six in the evening: half past eleven at night in London
    atlas = Atlas()
    lookups = Lookups(atlas, daily=2, clock=lambda: now[0])
    assert [failed(lookups, f"{n} Elm St") for n in (1, 2, 3)] == [None, None, "limit"]
    now[0] = local(16, 19, 30)  # the day has turned in London; here it is dinner
    assert failed(lookups, "4 Elm St") == "limit"
    assert lookups.status()["asked_today"] == 2
    now[0] = local(17, 0, 30)
    assert failed(lookups, "4 Elm St") is None and lookups.status()["asked_today"] == 1
    lookups.close()


def test_the_address_lists_today_is_the_restaurants_too():
    now = [local(16, 18, 30)]
    suggester = Suggester(Lister(), clock=lambda: now[0])
    suggester.suggest("12 Elm")
    now[0] = local(16, 19, 30)
    suggester.suggest("14 Elm")
    assert suggester.statuses()[0]["asked_today"] == 2
    now[0] = local(17, 0, 30)
    assert suggester.statuses()[0]["asked_today"] == 0
    suggester.close()


# --- the day's count outlives the hub -----------------------------------------------------------------------------


def restarted(counts: Asked) -> None:
    now = [local(16, 12)]
    first = Lookups(Atlas(), daily=3, asked=counts, clock=lambda: now[0])
    assert [failed(first, f"{n} Elm St") for n in (1, 2)] == [None, None]
    wait = first.drive_ahead(HOME, ELM)
    assert wait() is not None  # the drive right now is counted by itself
    first.close()
    again = Lookups(Atlas(), daily=3, traffic_daily=1, asked=counts, clock=lambda: now[0])  # the hub, started again
    assert again.status()["asked_today"] == 2
    assert [failed(again, f"{n} Elm St") for n in (3, 4)] == [None, "limit"]
    assert again.drive_ahead(HOME, ELM)() is None  # the day's one was asked before the restart
    now[0] = local(17, 12)
    assert failed(again, "4 Elm St") is None and again.status()["asked_today"] == 1
    again.close()
    assert counts.of("2026-11") == {}  # and the address list's months hold nothing of it


def test_a_hub_started_again_goes_on_counting_the_day_where_it_stopped():
    restarted(Asked())


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_on_postgresql_a_hub_started_again_goes_on_counting_the_day_where_it_stopped():
    import psycopg

    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS map_asked, schema_migrations")
    counts = PgAsked(DSN)
    try:
        restarted(counts)
    finally:
        counts.close()


def test_a_count_that_cannot_be_kept_never_fails_a_lookup():
    class Away(Asked):
        def add(self, service: str, month: str, askings: int) -> int:
            raise OSError("the database went away")

        def of(self, month: str) -> dict[str, int]:
            raise OSError("the database went away")

    lookups = Lookups(Atlas(), daily=2, asked=Away())
    assert [failed(lookups, f"{n} Elm St") for n in (1, 2, 3)] == [None, None, "limit"]
    lookups.close()


# --- a few threads, and no more -----------------------------------------------------------------------------------


def test_a_service_that_hangs_holds_a_few_threads_and_no_more():
    hangs = Hangs()
    lookups = Lookups(hangs, wait=0.02, daily=10_000)
    try:
        before = set(threading.enumerate())
        assert {failed(lookups, f"{n} Elm St") for n in range(40)} == {"unreachable"}
        waits = [lookups.drive_ahead(HOME, f"{n} Elm St") for n in range(40)]
        assert {wait() for wait in waits} == {None}
        assert len(started("maps", before)) <= 2 * ASKING_MOST
        assert hangs.asked <= 2 * ASKING_MOST  # the others were never sent: nobody was waiting any more
    finally:
        hangs.let_go.set()
        lookups.close()


def test_a_list_service_that_hangs_holds_a_few_threads_and_no_more():
    lister = Lister(hangs=True)
    suggester = Suggester(lister, wait=0.02, within=5.0)
    try:
        before = set(threading.enumerate())
        for n in range(40):
            with pytest.raises(LookupFailed):
                suggester.suggest(f"{n} Elm", via="google")
        assert len(started("addresses", before)) <= ASKING_MOST and lister.asked <= ASKING_MOST
    finally:
        lister.let_go.set()
        suggester.close()


def test_closing_stops_its_own_threads_and_nobody_else_s():
    others = Lookups(Atlas())  # somebody else's, still open: its threads have the same name
    assert failed(others) is None
    before = set(threading.enumerate())
    lookups = Lookups(Atlas())
    assert failed(lookups) is None and lookups.drive_ahead(HOME, ELM)() is not None
    mine = started("maps", before)
    assert mine
    lookups.close()
    for thread in mine:
        thread.join(5)
    assert not any(thread.is_alive() for thread in mine)
    assert failed(others, "14 Elm Street, Winchester, MA") is None, "the other one goes on asking"
    others.close()


# --- connections that are closed ----------------------------------------------------------------------------------

SERVICES = [Geocodio, Google, MapboxRoads, AzureRoads, Places, Mapbox, Azure, GloriaFood, Shipday]


@pytest.mark.parametrize("kind", SERVICES, ids=lambda kind: f"{kind.__module__.rsplit('.', 1)[-1]}.{kind.__name__}")
def test_a_service_closes_the_connection_it_opened_and_leaves_one_it_was_handed(kind):
    own = kind("a-key")
    assert not own._client.is_closed
    own.close()
    assert own._client.is_closed
    own.close()  # twice is once
    given = httpx.Client()
    try:
        handed = kind("a-key", client=given)
        handed.close()
        assert not given.is_closed
    finally:
        given.close()


def test_the_services_before_a_new_key_are_closed_once_nothing_can_still_be_asking_them():
    """Not at once: an asking that is on its way with the old key finishes. They are closed when the keys
    change the next time, or when the hub stops."""
    first, second, third = Atlas(), Atlas(), Atlas()
    lookups = Lookups(first)
    lookups.use(second)
    assert (first.closed, second.closed) == (0, 0)
    lookups.use(third)
    assert (first.closed, second.closed, third.closed) == (1, 0, 0)
    lookups.use(third)  # the same one again is not one to close
    assert (second.closed, third.closed) == (1, 0)
    lookups.close()
    assert (first.closed, second.closed, third.closed) == (1, 1, 1)
    lookups.close()
    assert third.closed == 1


def test_the_list_services_before_a_new_key_are_closed_too():
    first, second, third = Lister(), Lister(), Lister()
    suggester = Suggester(first)
    suggester.use(second)
    suggester.use(third)
    assert (first.closed, second.closed, third.closed) == (1, 0, 0)
    suggester.close()
    assert (first.closed, second.closed, third.closed) == (1, 1, 1)


def test_a_new_key_adds_no_filter_to_the_log():
    """httpx's own line about a request to Geocodio holds two street addresses, and is kept out of the log by
    a filter: one, however many times the key is typed."""
    made = [Geocodio("a-key")]
    had = len(logging.getLogger("httpx").filters)
    made += [Geocodio(f"key-{n}") for n in range(5)]
    assert len(logging.getLogger("httpx").filters) == had
    record = logging.LogRecord(
        "httpx",
        logging.INFO,
        "",
        0,
        "HTTP Request: %s %s",
        ("GET", httpx.URL("https://api.geocod.io/v2.1/distance?origin=1+Main+St")),
        None,
    )
    assert not logging.getLogger("httpx").filter(record)  # and it still keeps the addresses out
    for one in made:
        one.close()


# --- the keys of the other two services ---------------------------------------------------------------------------


def test_an_online_account_whose_key_is_replaced_is_closed_and_one_that_stays_is_not():
    """The keys never change in the middle of a round (`OnlineOrders.use` waits for it), and nothing else
    asks with a source: the one a new key replaces is closed at once."""
    first, stays = GloriaFood("key-1"), GloriaFood("key-2", account="second")
    online = OnlineOrders([first, stays])
    fresh = GloriaFood("key-3")
    online.use([fresh, stays])
    assert (first._client.is_closed, stays._client.is_closed, fresh._client.is_closed) == (True, False, False)
    again = GloriaFood("key-3")  # the same key, read again from the hub's keys: another object
    online.use([again, stays])
    assert (fresh._client.is_closed, again._client.is_closed, stays._client.is_closed) == (True, False, False)
    online.use(None)
    assert again._client.is_closed and stays._client.is_closed


def test_the_shipday_key_before_a_new_one_is_closed_once_nothing_can_still_be_asking_with_it():
    """Not at once: a person's tap (send this delivery, give it to that driver) may be on its way with it."""
    first, second, third = Shipday("key-1"), Shipday("key-2"), Shipday("key-3")
    board = ShipdayBoard(first)
    board.use(second)
    assert not first._client.is_closed
    board.use(third)
    assert (first._client.is_closed, second._client.is_closed, third._client.is_closed) == (True, False, False)
    board.use(None)
    assert (second._client.is_closed, third._client.is_closed) == (True, False)


def test_the_shipday_key_typed_again_keeps_the_one_in_force_and_closes_the_one_it_did_not_take():
    first, same = Shipday("key-1"), Shipday("key-1")
    board = ShipdayBoard(first)
    board.use(same)
    assert board.source is first
    assert (first._client.is_closed, same._client.is_closed) == (False, True)
    board.use(first)  # the very one in force, handed in again
    assert not first._client.is_closed
