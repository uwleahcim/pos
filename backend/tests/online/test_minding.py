"""What two threads share of the pushes (pos.online.service; docs/security.md, "The door"): a push is let in
on the server's thread while the minute's round runs on its own, so the hub's tries of its way in, what it
turned away and which restaurant is which account are kept under one small lock, and none of them grows
without end."""

from __future__ import annotations

import threading

from pos.online.accounts import Account
from pos.online.service import KNOCKS_MOST, RESTAURANTS_MOST, WRONG_KEY, OnlineOrders

from .hub import NOW, PUSH_KEY, FakeFood, Hub
from .orders import order, row


def lunch(number: int = 301, **more) -> dict:
    return {**order(number, [row("Sweet & Sour Chicken", 2)]), **more}


def _watched(name: str) -> property:
    def get(self):
        assert self.__dict__["_minding"].locked(), f"{name} was read without its lock"
        return self.__dict__[name]

    def put(self, value):
        assert self.__dict__["_minding"].locked(), f"{name} was written without its lock"
        self.__dict__[name] = value

    return property(get, put)


class Watched(OnlineOrders):
    """The online orders, with every look at what two threads share checked for its lock."""

    _knocks = _watched("_knocks")
    _refused = _watched("_refused")
    _refusals = _watched("_refusals")
    _restaurants = _watched("_restaurants")


def test_what_two_threads_share_of_the_pushes_is_only_touched_under_its_lock():
    second = FakeFood("second", key="key-of-the-second-restaurant")
    hub = Hub(push=True, more=(second,), accounts=(Account("second", "Uptown"),))
    hub.online.__class__ = Watched
    # a try of the way in, as it arrives at the API
    word = hub.online.expect()
    assert hub.push(lunch(), key=word).status_code == 401
    assert hub.online.arrived(word) is True and hub.online.arrived(word) is False
    # pushes that are turned away
    assert hub.push(lunch(), key=None).status_code == 401
    assert hub.push(lunch(), key="somebody-else's-key").status_code == 401
    # an order that says its restaurant, by a push and by the asking; and one that only has its number
    assert hub.push(lunch(301, restaurant_id=77, restaurant_key=second.key)).status_code == 200
    second.queue.append(lunch(302, restaurant_id=77, restaurant_key=second.key))
    hub.accept()
    assert hub.online.whose({"restaurant_id": 77}) == "second"
    assert hub.online.whose({"restaurant_id": 78}) == ""
    # what the door says it turned away, a new key, and the accounts named again
    hub.online.heard(3, NOW, False, NOW)
    status = hub.status()
    assert status["push"]["refused"] == {"at_ms": NOW, "reason": WRONG_KEY, "count": 5}
    hub.online.use_push_key("another-key-for-pushes-000000001")
    hub.online.use(hub.online.sources, [Account("second", "Uptown")])
    assert hub.status()["push"]["refused"] is None
    assert hub.online.whose({"restaurant_id": 77}) == "second", "found again, in what was written down"


def test_the_hub_s_tries_and_the_restaurants_it_knows_do_not_grow_without_end():
    hub = Hub(push=True)
    words = [hub.online.expect() for _ in range(KNOCKS_MOST * 3)]
    assert len(hub.online._knocks) == KNOCKS_MOST
    assert hub.push(lunch(), key=words[0]).status_code == 401 and hub.online.arrived(words[0]) is False
    assert hub.push(lunch(), key=words[-1]).status_code == 401 and hub.online.arrived(words[-1]) is True
    for n in range(RESTAURANTS_MOST + 50):
        assert hub.push(lunch(1000 + n, restaurant_id=5000 + n), key=PUSH_KEY).status_code == 200
        hub.online.whose({"restaurant_id": 5000 + n})
    assert len(hub.online._restaurants) <= RESTAURANTS_MOST


def test_many_threads_knocking_at_once_are_each_counted():
    hub = Hub(push=True)
    online = hub.online
    started = threading.Barrier(8)

    def knock() -> None:
        started.wait()
        for _ in range(200):
            try:
                online.admit("somebody-else's-key")
            except Exception:  # noqa: BLE001 - turned away, as it should be
                pass
            online.arrived(online.expect())

    threads = [threading.Thread(target=knock) for _ in range(8)]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join()
    assert online._refusals == 8 * 200
    assert len(online._knocks) <= KNOCKS_MOST
