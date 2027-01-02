"""Audit of 2026-11-29, 4.2: the menu under more than one hand at a time. A read of the menu from the
database is one picture of it, not thirty tables read while somebody saves; an 86 the database would not
take is not on this hub's board either; the board set through the location's other hub reaches this one;
an answer that is being worked out while the menu is exchanged is worked out from one menu; and the answers
kept for the screens are a handful, whatever a caller asks for."""

from __future__ import annotations

import copy
import os
import threading
from contextlib import contextmanager
from dataclasses import replace
from datetime import UTC, datetime
from decimal import Decimal
from typing import Any

import pytest
from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.menu.defs import Availability, Definitions
from pos.menu.service import KEPT_MOST, MenuService, load_definitions
from pos.menu.store import ReadOnlyError
from pos.sync.oplog import OpStore

from .test_store import TABLES, same

DSN = os.environ.get("POS_TEST_DATABASE_URL")
postgres = pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
DINNER = datetime(2026, 10, 28, 18, 30, tzinfo=UTC)


class Kept:
    """Stands in for the menu's store: the menu and its 86 board as the database holds them."""

    role = "primary"

    def __init__(self, defs: Definitions) -> None:
        self.defs = defs
        self.board: dict[str, Availability] = {}
        self.rev = 1
        self.refuses: Exception | None = None
        self.while_reading_board = lambda: None

    def is_empty(self) -> bool:
        return False

    def load(self, localizer: Any = None) -> Definitions:
        return self.defs

    def revision(self) -> int:
        return self.rev

    def marks(self) -> tuple[int, str]:
        return self.rev, repr(sorted(self.board.items()))

    def ahead_due(self, day: Any) -> bool:
        return False  # no prices wait for a day here: tests/menu/test_prices_ahead_api.py

    def availability(self) -> dict[str, Availability]:
        board = dict(self.board)
        self.while_reading_board()  # what happens elsewhere before the answer is back
        return board

    def set_availability(self, state: Availability | None, target: str) -> None:
        if self.refuses is not None:
            raise self.refuses
        if state is None or (state.status == "available" and state.remaining is None):
            self.board.pop(target, None)
        else:
            self.board[target] = state

    def set_availabilities(self, states: dict[str, Availability | None]) -> None:
        for target, state in states.items():
            self.set_availability(state, target)

    def save(self, defs: Definitions, *, actor: str | None = None, expect: int | None = None) -> Any:
        raise AssertionError("not in these tests")


def hub(kept: Kept | None = None) -> tuple[MenuService, Kept, list[int]]:
    kept = kept or Kept(load_definitions("example"))
    service = MenuService(store=kept, now=lambda: DINNER)
    told: list[int] = []
    service.on_change = lambda: told.append(1)
    return service, kept, told


# --- an 86 the database would not take ----------------------------------------------------------------------


def test_a_dish_the_database_would_not_86_is_not_86d_on_this_hub_either():
    """The hub marked the dish on its own board first and wrote it down after: when the database said no
    (a standby, a database that went away) the screen was told it failed, and this hub went on refusing the
    dish all the same, until it was restarted."""
    service, kept, told = hub()
    kept.refuses = OSError("the database went away")
    with pytest.raises(OSError):
        service.set_availability("GTC:quart", "sold_out", by="amy")
    assert service.engine.status_of("GTC:quart") == "available" and service.eighty_sixed() == []
    assert told == []  # no screen was told of an 86 that is none
    kept.refuses = None
    service.set_availability("GTC:quart", "sold_out", by="amy")
    assert service.engine.status_of("GTC:quart") == "sold_out" and told == [1]
    # and a dish that could not be brought back stays 86'd
    kept.refuses = OSError("the database went away")
    with pytest.raises(OSError):
        service.set_availability("GTC:quart", "available")
    assert service.engine.status_of("GTC:quart") == "sold_out" and told == [1]


def test_a_number_left_the_database_would_not_take_is_not_on_the_dish():
    service, kept, _ = hub()
    kept.refuses = OSError("the database went away")
    with pytest.raises(OSError):
        service.set_availability("GTC:quart", "available", remaining=5)
    assert service.counts() == {}


def test_an_86_on_a_standby_is_answered_as_a_standby_and_not_as_a_fault():
    service, kept, _ = hub()
    kept.refuses = ReadOnlyError("this database is a standby")
    c = TestClient(create_app(OpStore(), menu=service), raise_server_exceptions=False)
    answer = c.post("/menu/86", json={"target_id": "GTC:quart", "status": "sold_out", "by": "Amy"})
    assert answer.status_code == 503 and answer.json()["detail"] == {"error": "read_only"}
    assert c.get("/menu/86").json() == {"items": []}


# --- the board set through the other hub --------------------------------------------------------------------


def test_the_board_set_through_the_other_hub_reaches_this_one():
    """A hub looked for a new menu every two seconds and never for a new 86 board: what was 86'd through the
    location's other hub was not 86'd here until this hub was restarted, and after a failover the hub that
    took over sold from the board as it stood when it was started."""
    service, kept, told = hub()
    assert service.refresh(force=True) is False and told == []
    at = datetime(2026, 10, 28, 18, 0, tzinfo=UTC)
    kept.board["GTC:quart"] = Availability("GTC:quart", "sold_out", None, "out of chicken", "amy", at)
    assert service.refresh(force=True) is True
    assert service.engine.status_of("GTC:quart") == "sold_out" and told == [1]
    assert service.refresh(force=True) is False and told == [1]  # nothing new: no screen reads the menu again
    del kept.board["GTC:quart"]  # brought back there
    assert service.refresh(force=True) is True and service.eighty_sixed() == [] and told == [1, 1]


def test_what_this_hub_86d_itself_is_not_news_to_it():
    service, kept, told = hub()
    service.set_availability("GTC:quart", "sold_out", by="amy")
    service.set_availability("GTC:pint", "available", remaining=5)
    service.take({"GTC:pint": 2})
    said = len(told)
    assert service.refresh(force=True) is False and len(told) == said
    assert service.engine.count_of("GTC:pint").remaining == 3


def test_a_dish_sold_while_the_menu_is_read_again_still_counts():
    """The menu is exchanged for the one just read from the database, board and all. A dish rung in that
    instant took its number down on the menu being thrown away: the new one said one more than there was."""
    service, kept, _ = hub()
    service.set_availability("GTC:quart", "available", remaining=5)
    rung = threading.Thread(target=lambda: service.take({"GTC:quart": 1}))

    def ring_now() -> None:
        kept.while_reading_board = lambda: None
        rung.start()
        rung.join(0.3)  # done by now, unless it is made to wait for the menu

    kept.while_reading_board = ring_now
    kept.rev += 1  # a menu saved elsewhere
    assert service.refresh(force=True) is True
    rung.join(10)
    assert not rung.is_alive()
    assert service.engine.count_of("GTC:quart").remaining == 4 and kept.board["GTC:quart"].remaining == 4


# --- one menu for one answer --------------------------------------------------------------------------------


def without(defs: Definitions, item: str) -> Definitions:
    """The menu with one dish taken off it altogether."""

    def theirs(kind: str, owner: str) -> bool:
        return (kind == "item" and owner == item) or (kind == "variant" and owner.startswith(f"{item}:"))

    out = copy.copy(defs)
    out.items = {k: v for k, v in defs.items.items() if k != item}
    out.variants = {k: v for k, v in defs.variants.items() if v.item != item}
    out.entries = [e for e in defs.entries if e.item != item]
    out.attachments = [a for a in defs.attachments if not theirs(a.owner_kind, a.owner)]
    out.overrides = [o for o in defs.overrides if not theirs(o.owner_kind, o.owner)]
    out.recipes = [r for r in defs.recipes if not theirs(r.owner_kind, r.owner)]
    return out


def test_a_menu_exchanged_in_the_middle_of_an_answer_does_not_tear_it():
    """The menu a screen asks for is worked out section by section, each dish looked up again as it goes. A
    save that landed in the middle exchanged the menu under it: a dish of the old one was looked up in the
    new one, where it is gone, and the screen got an error instead of a menu."""
    defs = load_definitions("example")
    service = MenuService(defs, now=lambda: DINNER)
    before = service.menus("pos", "en", DINNER)
    assert "GTC" in str(before)
    real = service.engine.menu_for

    def and_then_saved(*args: Any, **kwargs: Any) -> Any:
        found = real(*args, **kwargs)
        service.save(without(defs, "GTC"), actor="mike")  # the editor saves as the answer is half made
        return found

    service.engine.menu_for = and_then_saved  # type: ignore[method-assign]
    assert service.menus("pos", "en", DINNER) == before  # the menu as it was when it was asked for
    assert "GTC" not in str(service.menus("pos", "en", DINNER))  # and the next one asked gets the new one


def test_a_dish_looked_up_while_the_menu_is_exchanged_is_one_dish():
    defs = load_definitions("example")
    service = MenuService(defs, now=lambda: DINNER)
    before = service.item("GTC", "dinner:87")
    real = service.engine.item_detail

    def and_then_saved(*args: Any, **kwargs: Any) -> Any:
        found = real(*args, **kwargs)
        service.save(without(defs, "GTC"), actor="mike")
        return found

    service.engine.item_detail = and_then_saved  # type: ignore[method-assign]
    assert service.item("GTC", "dinner:87") == before


# --- the answers kept for the screens -----------------------------------------------------------------------


def test_no_more_answers_are_kept_than_there_are_kinds_of_screen():
    """`GET /menu?locale=` kept the whole answer for every language and channel anybody ever asked for, by
    whatever name: a few hundred kilobytes each, for as long as the hub ran."""
    service = MenuService(load_definitions("example"), now=lambda: DINNER)
    english = service.menus("pos", "en")
    for n in range(40):
        assert service.menus("pos", f"x-{n}")  # the menu in a language nobody speaks is still the menu
    assert len(service._kept) <= KEPT_MOST <= 16
    assert service.menus("pos", "en") == english
    # the ones the screens do ask for stay kept: the same answer, not one worked out again
    kept = service.menus("pos", "zh")
    service.menus("online", "en")
    assert service.menus("pos", "zh") is kept


# --- on PostgreSQL ------------------------------------------------------------------------------------------


@pytest.fixture
def store():
    import psycopg

    from pos.menu.store import MenuStore

    with psycopg.connect(DSN) as conn:
        for table in TABLES:
            conn.execute(f"DROP TABLE IF EXISTS {table}, schema_migrations CASCADE")
    s = MenuStore(DSN)
    yield s
    s.close()


class Interrupted:
    """A pool whose connections do something else right after they are told a thing that matches."""

    def __init__(self, pool: Any, after: str, then: Any) -> None:
        self._pool, self._after, self._then = pool, after, then
        self.told: list[str] = []

    def close(self) -> None:
        self._pool.close()

    @contextmanager
    def connection(self, *args: Any, **kwargs: Any):
        outer = self

        class Listening:
            def __init__(self, conn: Any) -> None:
                self._conn = conn

            def execute(self, sql: Any, *more: Any, **how: Any) -> Any:
                said = " ".join(str(sql).split())
                outer.told.append(said)
                answer = self._conn.execute(sql, *more, **how)
                if outer._after in said and outer._then is not None:
                    then, outer._then = outer._then, None
                    answer = answer.fetchall()  # read to the end before anything else happens
                    then()
                    return _Rows(answer)
                return answer

            def __getattr__(self, name: str) -> Any:
                return getattr(self._conn, name)

        with self._pool.connection(*args, **kwargs) as conn:
            yield Listening(conn)


class _Rows:
    def __init__(self, rows: list[Any]) -> None:
        self._rows = rows

    def fetchall(self) -> list[Any]:
        return self._rows

    def fetchone(self) -> Any:
        return self._rows[0] if self._rows else None


@postgres
def test_a_menu_saved_in_the_middle_of_a_read_is_read_as_it_was(store):
    """The read is thirty tables, one after another. A save that landed between two of them gave a menu
    that never was: the dishes of before the save with the sizes and prices of after it."""
    from pos.menu.store import MenuStore

    defs = load_definitions("example")
    store.save(defs, actor="import")
    before = store.load(defs.localizer)
    editor = MenuStore(DSN)

    def saved_meanwhile() -> None:
        edited = editor.load(defs.localizer)
        edited.items["GTC"] = replace(edited.items["GTC"], names={**edited.items["GTC"].names, "en": "Renamed"})
        edited.variants["GTC:pint"] = replace(edited.variants["GTC:pint"], base_price=Decimal("99.00"))
        assert editor.save(edited, actor="mike").updated == 2

    real = store._pool
    store._pool = Interrupted(real, "SELECT * FROM item", saved_meanwhile)
    try:
        during = store.load(defs.localizer)
    finally:
        store._pool = real
    try:
        same(before, during)  # all of it as it was: the dish's old name and its old price
        after = store.load(defs.localizer)
        assert after.items["GTC"].names["en"] == "Renamed"
        assert after.variants["GTC:pint"].base_price == Decimal("99.00")
    finally:
        editor.close()


@postgres
def test_a_database_that_takes_no_writes_says_so_in_the_menu_s_own_words(store):
    """A standby answers a write with PostgreSQL's own error; the menu's store passed it on as it came, and
    the screen was told the hub had broken (500) where it should move on to the other hub (503)."""
    from psycopg.rows import dict_row

    from pos import db
    from pos.menu.store import MenuStore

    defs = load_definitions("example")
    store.save(defs, actor="import")
    standby = MenuStore.__new__(MenuStore)  # reads, and is refused every write, as a standby is
    standby._pool = db.pool(f"{DSN}?options=-c%20default_transaction_read_only%3Don", row_factory=dict_row)
    try:
        same(defs, standby.load(defs.localizer))
        at = datetime(2026, 10, 27, 19, 0, tzinfo=UTC)
        with pytest.raises(ReadOnlyError):
            standby.set_availability(Availability("GTC:quart", "sold_out", None, None, "amy", at), "GTC:quart")
        edited = standby.load(defs.localizer)
        edited.variants["GTC:pint"] = replace(edited.variants["GTC:pint"], base_price=Decimal("14.50"))
        with pytest.raises(ReadOnlyError):
            standby.save(edited, actor="mike")
    finally:
        standby.close()
    assert store.availability() == {} and store.load().variants["GTC:pint"].base_price != Decimal("14.50")


@postgres
def test_on_postgresql_the_board_set_through_one_hub_reaches_the_other(store):
    from pos.menu.store import MenuStore

    one = MenuService(load_definitions("example"), store=store)
    others = MenuStore(DSN)
    try:
        other = MenuService(store=others)
        told: list[int] = []
        other.on_change = lambda: told.append(1)
        assert other.refresh(force=True) is False
        one.set_availability("GTC:quart", "sold_out", by="amy")
        one.set_availability("GTC:pint", "available", remaining=5, by="amy")
        assert other.refresh(force=True) is True and told == [1]
        assert other.engine.status_of("GTC:quart") == "sold_out" and other.engine.count_of("GTC:pint").remaining == 5
        one.take({"GTC:pint": 2})  # a count that only went down is news as well
        assert other.refresh(force=True) is True and other.engine.count_of("GTC:pint").remaining == 3
        assert one.refresh(force=True) is False  # its own doing is no news to the hub that did it
        assert other.refresh(force=True) is False and told == [1, 1]
    finally:
        others.close()
