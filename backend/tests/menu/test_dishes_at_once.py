"""Every dish at once (`GET /menu/items`) is written once for the screens that ask together.

Told that the menu was saved, every screen asks for all its dishes in the same instant, to keep them for
the time no hub answers (ADR 6). For the restaurant's menu that answer is over nine megabytes and took the
hub more than half a second to work out and write, once for every screen that asked: twenty screens held the
hub for eighteen seconds, and every other read waited behind them (audit of 2026-12-24, part 2, finding 2).

The menu service makes such an answer once for everybody who asks while the menu stands as it does
(`MenuService.once`), and the hub keeps it as it travels: its ETag and its bytes, compressed."""

from __future__ import annotations

import gzip
import threading
from datetime import datetime, timedelta
from typing import Any

import pytest
from fastapi.encoders import jsonable_encoder
from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.api.conditional import etag_of
from pos.menu import MenuEngine
from pos.menu.service import KEPT_MOST, MenuService, load_definitions
from pos.sync.oplog import OpStore

from ..conftest import T0


class Clock:
    """The clock the menu goes by, moved by the test. `read` is set whenever somebody looks at it."""

    def __init__(self) -> None:
        self.at = datetime(2026, 11, 13, 18, 0, 0)
        self.read = threading.Event()

    def __call__(self) -> datetime:
        at = self.at  # before the word that it was read: a tick after that word is not what the reader saw
        self.read.set()
        return at

    def tick(self) -> None:
        self.at += timedelta(seconds=1)


@pytest.fixture
def clock() -> Clock:
    return Clock()


@pytest.fixture
def menu(clock: Clock) -> MenuService:
    return MenuService(load_definitions("example"), now=clock)


@pytest.fixture
def client(menu: MenuService) -> TestClient:
    return TestClient(create_app(OpStore(physical=lambda: T0), menu=menu))


@pytest.fixture
def looked(monkeypatch: pytest.MonkeyPatch) -> list[str]:
    """Every dish the hub looks up, as it does: the work that writing every dish at once is made of."""
    seen: list[str] = []
    plain = MenuService.item

    def counted(self: MenuService, item_id: str, entry_id: str | None = None, locale: str = "en") -> dict[str, Any]:
        seen.append(item_id)
        return plain(self, item_id, entry_id, locale)

    monkeypatch.setattr(MenuService, "item", counted)
    return seen


def quart(answer: Any) -> str:
    dish = next(d for d in answer.json()["items"] if d["item"] == "GTC")
    return next(v["status"] for v in dish["variants"] if v["variant_id"] == "GTC:quart")


# The menu service: one answer for everybody who asks while the menu stands as it does -----------------------


def test_what_is_made_of_the_menu_is_made_once_for_those_who_ask_in_the_same_second(menu: MenuService, clock: Clock):
    made: list[MenuService] = []

    def make(still: MenuService) -> object:
        made.append(still)
        return object()

    first = menu.once("dishes", make)
    assert menu.once("dishes", make) is first and len(made) == 1  # the same second: not made again
    assert made[0].engine is menu.engine and made[0].revision == menu.revision  # made of the menu as it stands
    assert menu.once("drinks", make) is not first and len(made) == 2  # something else that was asked for
    assert menu.once("dishes", make) is first and len(made) == 2

    menu.set_availability("GTC:quart", "sold_out")
    after = menu.once("dishes", make)
    assert after is not first  # an 86 in the same second: never the answer from before it
    clock.tick()
    later = menu.once("dishes", make)
    assert later is not after  # the clock moved: lunch may have ended
    menu.save(menu.defs, actor="test")
    assert menu.once("dishes", make) is not later  # a save
    assert len(made) == 5


def test_an_answer_finished_after_the_menu_changed_is_not_given_as_the_new_menus(menu: MenuService):
    """It is made of the menu as it stood when it was asked for: a save that lands while it is being made
    does not reach the copy it is made from, and the next caller gets one made of the menu saved."""
    seen: list[Any] = []

    def saved_meanwhile(still: MenuService) -> str:
        before = still.engine
        menu.save(menu.defs, actor="test")
        seen.append((still.engine is before, still.revision))
        return "of the menu before"

    assert menu.once("dishes", saved_meanwhile) == "of the menu before"
    assert seen == [(True, 0)] and menu.revision == 1
    assert menu.once("dishes", lambda still: f"of revision {still.revision}") == "of revision 1"


def test_a_menu_put_in_place_is_not_answered_from_the_one_before_it_though_the_change_is_not_counted_yet(
    menu: MenuService, clock: Clock
):
    """A save picked up from the database puts the new menu in place and then counts the change (`refresh`):
    a caller that comes in between gets an answer of the new menu."""
    assert menu.once("dishes", lambda still: still.engine) is menu.engine
    menu.engine = MenuEngine(menu.defs, now=clock)
    assert menu.once("dishes", lambda still: still.engine) is menu.engine


def test_a_caller_that_waited_for_the_answer_takes_it_though_the_second_moved_on(menu: MenuService, clock: Clock):
    """Every dish at once takes the hub half a second: for the screens that asked while it was being written
    the clock's second has mostly changed by the time it is. They asked before it was finished, and get it."""
    writing, finish = threading.Event(), threading.Event()
    made: list[int] = []

    def slow(still: MenuService) -> str:
        made.append(1)
        writing.set()
        assert finish.wait(5)
        return "the answer"

    answers: list[str] = []
    first = threading.Thread(target=lambda: answers.append(menu.once("dishes", slow)))
    first.start()
    assert writing.wait(5)
    clock.read.clear()
    second = threading.Thread(target=lambda: answers.append(menu.once("dishes", slow)))
    second.start()
    assert clock.read.wait(5)  # the second caller has asked, and waits behind the first
    clock.tick()
    finish.set()
    first.join(5)
    second.join(5)
    assert answers == ["the answer", "the answer"] and made == [1]
    # asked in the second after the one its making began in: however late it was finished, it is of then
    assert menu.once("dishes", lambda still: "a new one") == "a new one"


def test_an_answer_that_could_not_be_made_is_not_kept_and_holds_nobody_up(menu: MenuService):
    def broken(still: MenuService) -> str:
        raise KeyError("a dish that is gone")

    with pytest.raises(KeyError):
        menu.once("dishes", broken)
    assert menu.once("dishes", lambda still: "made") == "made"


def test_no_more_answers_are_kept_than_the_most_and_the_one_asked_for_longest_ago_goes(menu: MenuService):
    made: list[int] = []

    def make(still: MenuService) -> object:
        made.append(1)
        return object()

    for asked in range(KEPT_MOST):
        menu.once(asked, make)
    menu.once(0, make)  # asked for again: the last asked for now
    assert len(made) == KEPT_MOST
    menu.once("one more", make)
    menu.once(0, make)
    assert len(made) == KEPT_MOST + 1  # still kept
    menu.once(1, make)
    assert len(made) == KEPT_MOST + 2  # let go for the one more


# The hub: every dish at once, written once ---------------------------------------------------------------


def test_every_dish_at_once_is_written_once_for_the_screens_that_ask_together(
    client: TestClient, menu: MenuService, looked: list[str]
):
    first = client.get("/menu/items")
    dishes = len(looked)
    assert first.status_code == 200 and dishes == 8
    again = client.get("/menu/items")
    assert len(looked) == dishes  # no dish was looked up again
    assert again.status_code == 200 and again.content == first.content
    assert again.headers["etag"] == first.headers["etag"]
    assert first.json() == {"revision": menu.revision, "items": jsonable_encoder(menu.details())}


def test_a_screen_that_has_every_dish_already_is_told_so_and_no_dish_is_looked_up(
    client: TestClient, menu: MenuService, looked: list[str]
):
    first = client.get("/menu/items")
    dishes = len(looked)
    same = client.get("/menu/items", headers={"if-none-match": first.headers["etag"]})
    assert same.status_code == 304 and same.content == b"" and same.headers["etag"] == first.headers["etag"]
    assert "content-type" not in same.headers and "content-encoding" not in same.headers
    assert len(looked) == dishes
    other = client.get("/menu/items", headers={"if-none-match": 'W/"another"'})
    assert other.status_code == 200 and other.content == first.content and len(looked) == dishes

    assert quart(first) == "available"
    menu.set_availability("GTC:quart", "sold_out")
    changed = client.get("/menu/items", headers={"if-none-match": first.headers["etag"]})
    assert changed.status_code == 200 and changed.headers["etag"] != first.headers["etag"]
    assert quart(changed) == "sold_out" and len(looked) == 2 * dishes


def test_every_dish_at_once_travels_compressed_or_plain_under_the_one_etag(client: TestClient):
    """The app accepts gzip and gets the bytes the hub keeps; a client that does not gets them unpacked. The
    ETag is of the plain answer either way, as for every other read (`pos.api.conditional`)."""
    packed = client.get("/menu/items", headers={"accept-encoding": "gzip"})
    plain = client.get("/menu/items", headers={"accept-encoding": "identity"})
    assert packed.status_code == plain.status_code == 200
    assert packed.headers["content-encoding"] == "gzip" and "content-encoding" not in plain.headers
    assert "accept-encoding" in packed.headers["vary"].lower()
    assert packed.headers["content-type"] == plain.headers["content-type"] == "application/json"
    assert int(plain.headers["content-length"]) == len(plain.content)
    assert int(packed.headers["content-length"]) < len(plain.content)
    assert packed.content == plain.content  # the client unpacked it
    assert packed.headers["etag"] == plain.headers["etag"] == etag_of(plain.content)


def test_the_bytes_kept_are_the_ones_that_travel_to_a_caller_that_accepts_gzip(
    client: TestClient, monkeypatch: pytest.MonkeyPatch
):
    """Nothing is unpacked and packed again for the app; only for the rare caller that takes no gzip."""
    unpacked: list[int] = []
    plain = gzip.decompress

    def counted(data: bytes) -> bytes:
        unpacked.append(len(data))
        return plain(data)

    monkeypatch.setattr(gzip, "decompress", counted)
    client.get("/menu/items", headers={"accept-encoding": "gzip"})
    client.get("/menu/items", headers={"accept-encoding": "gzip, deflate"})
    assert unpacked == []
    client.get("/menu/items", headers={"accept-encoding": "identity"})
    assert len(unpacked) == 1


def test_a_saved_menu_is_written_anew_at_once_and_says_its_own_revision(
    client: TestClient, menu: MenuService, looked: list[str]
):
    first = client.get("/menu/items")
    dishes = len(looked)
    menu.save(menu.defs, actor="test")
    saved = client.get("/menu/items")  # in the same second
    assert (first.json()["revision"], saved.json()["revision"]) == (0, 1)
    assert len(looked) == 2 * dishes


def test_every_dish_at_once_is_written_anew_when_the_clock_moved(client: TestClient, clock: Clock, looked: list[str]):
    client.get("/menu/items")
    dishes = len(looked)
    clock.tick()  # lunch may have ended, a dish that was out until now may be back
    client.get("/menu/items")
    assert len(looked) == 2 * dishes


def test_each_channel_and_language_has_an_answer_of_its_own(client: TestClient, menu: MenuService, looked: list[str]):
    english = client.get("/menu/items")
    chinese = client.get("/menu/items", params={"locale": "zh"})
    nowhere = client.get("/menu/items", params={"channel": "no such channel"})
    asked = len(looked)
    assert english.json()["items"][0]["name"] == "Egg roll" and chinese.json()["items"][0]["name"] == "蛋卷"
    assert nowhere.json() == {"revision": 0, "items": []}
    assert client.get("/menu/items").content == english.content
    assert client.get("/menu/items", params={"locale": "zh"}).content == chinese.content
    assert client.get("/menu/items", params={"channel": "no such channel"}).content == nowhere.content
    assert len(looked) == asked
