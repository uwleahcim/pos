"""Audit of 2026-11-29, 4.3: order numbers run through the day of service, from 4 in the morning to 4 the
next (`pos.localtime.service_day`), like the day's sales and everything else of a day. They ran through the
calendar day: a bar still taking orders at half past midnight went back to number 1, with the evening's
number 1 still on the shelf, and a hub started in the afternoon counted on from an order of the small hours,
which belongs to the night before."""

from __future__ import annotations

from datetime import date

import pytest
from fastapi.testclient import TestClient

from pos import localtime
from pos.api.app import create_app
from pos.menu.service import MenuService, load_definitions
from pos.orders.numbers import OrderNumbers, PgOrderNumbers
from pos.printing.service import PrintService
from pos.settings import SettingStore
from pos.sync.hlc import HLC
from pos.sync.oplog import OpStore
from pos.tax import massachusetts

from .. import both
from ..conftest import make_op

kept_in = both.versions("order_number", hubs={"default_numbers": (OrderNumbers, PgOrderNumbers)})
"""Every test here is run on both versions of the count, and every hub it builds counts in the one the test
is about (tests/both.py)."""

HOUR = 3_600_000
DAY = date(2027, 1, 15)
OPENS, CLOSES = localtime.service_day(DAY)  # 4 in the morning of the 15th to 4 in the morning of the 16th
EVENING = OPENS + 17 * HOUR  # 9 in the evening
AFTER_MIDNIGHT = OPENS + 20 * HOUR + HOUR // 2  # half past midnight: the 16th on the calendar


def numbers(store: OpStore, **said) -> OrderNumbers:
    """The count of a hub on that order log."""
    return both.store(lambda: OrderNumbers(store, **said), lambda dsn: PgOrderNumbers(dsn, store, **said))


class Hub:
    """A hub whose clock the test holds. `again()` is the hub started again on the same orders."""

    def __init__(self, at: int) -> None:
        self.at = at
        self.store = OpStore(physical=lambda: self.at)
        self.again()
        self._n = 0

    def again(self) -> None:
        self.client = TestClient(
            create_app(
                self.store,
                menu=MenuService(load_definitions("restaurant")),
                taxes=massachusetts(),
                printing=PrintService([]),
                location="China Sky",
                today=lambda: localtime.day_of(self.at),
                settings=SettingStore(),
            )
        )

    def takeout(self, at: int | None = None) -> int:
        """A takeout order opened now (or at `at`, the clock moving there): the number the hub gave it."""
        self.at = self.at if at is None else at
        self._n += 1
        order_id = f"o{self._n}"
        create = {
            "op_id": f"{order_id}-a",
            "order_id": order_id,
            "hlc": str(HLC(self.at, 0, "t1")),
            "device": "t1",
            "kind": "create",
            "data": {"order_type": "takeout", "channel": "counter", "customer_name": "Linda"},
        }
        answer = self.client.post(f"/orders/{order_id}/ops", json=[create]).json()
        assert answer["refused"] == []
        return self.client.get(f"/orders/{order_id}").json()["fields"]["order_no"]


def test_an_order_after_midnight_takes_the_evenings_next_number():
    hub = Hub(EVENING)
    assert (hub.takeout(), hub.takeout()) == (1, 2)
    assert hub.takeout(AFTER_MIDNIGHT) == 3  # the same night: number 1 is still on the shelf


def test_a_hub_started_again_after_midnight_picks_up_the_evenings_numbers():
    hub = Hub(EVENING)
    assert (hub.takeout(), hub.takeout()) == (1, 2)
    hub.at = AFTER_MIDNIGHT
    hub.again()
    assert hub.takeout() == 3


def test_the_numbers_start_again_when_the_night_is_over_and_not_before():
    hub = Hub(EVENING)
    assert (hub.takeout(), hub.takeout(AFTER_MIDNIGHT)) == (1, 2)
    assert hub.takeout(CLOSES - 60_000) == 3  # a minute before 4 in the morning
    assert hub.takeout(CLOSES) == 1  # 4 in the morning: the next day of service
    assert hub.takeout(CLOSES + HOUR) == 2


def test_an_order_of_the_small_hours_does_not_count_for_the_day_that_follows():
    hub = Hub(OPENS - 2 * HOUR)  # 2 in the morning of the 15th: still the night of the 14th
    assert (hub.takeout(), hub.takeout()) == (1, 2)
    hub.at = OPENS + 13 * HOUR  # 5 in the afternoon of the 15th
    hub.again()
    assert hub.takeout() == 1


def test_started_again_the_count_reads_that_day_of_service_alone():
    """What `OrderNumbers` asks of the store when it starts a day: the orders opened in that day of service,
    not every order since."""
    asked: list[tuple[int | None, int | None]] = []

    class Told(OpStore):
        def index(self, **how):  # type: ignore[override]
            asked.append((how.get("opened_since"), how.get("opened_until")))
            return super().index(**how)

    at = [EVENING]
    store = Told(physical=lambda: at[0])
    store.append([make_op("create", "o1", at=EVENING - 1_800_000_000_000, order_no=4, order_type="takeout")])
    assert numbers(store).next() == 5
    assert asked == [(OPENS, CLOSES)]


@pytest.mark.parametrize("zone", ["America/New_York", "America/Los_Angeles", "Asia/Tokyo"])
def test_the_day_is_the_restaurants_wherever_the_hub_runs(monkeypatch, zone):
    monkeypatch.setenv("POS_TIMEZONE", zone)
    opens, closes = localtime.service_day(DAY)
    hub = Hub(opens + 17 * HOUR)
    assert (hub.takeout(), hub.takeout(opens + 21 * HOUR)) == (1, 2)  # 1 in the morning there
    assert hub.takeout(closes + 60_000) == 1


def test_a_day_whose_orders_could_not_be_read_is_counted_when_they_can():
    """The first order of a day finds the database away: the count must not go on from yesterday's last
    number, nor start at 1 over the numbers the day already has, once the database is back."""
    away = [False]

    class Flaky(OpStore):
        def index(self, **how):  # type: ignore[override]
            if away[0]:
                raise OSError("the database went away")
            return super().index(**how)

    at = [EVENING - 24 * HOUR]
    store = Flaky(physical=lambda: at[0])
    count = numbers(store)
    assert [count.next() for _ in range(7)] == [1, 2, 3, 4, 5, 6, 7]  # yesterday
    at[0] = EVENING
    store.append([make_op("create", "o1", at=EVENING - 1_800_000_000_000, order_no=2, order_type="takeout")])
    away[0] = True
    with pytest.raises(OSError):
        count.next()
    away[0] = False
    assert count.next() == 3


def test_a_hub_told_that_the_first_numbers_are_somebody_elses_starts_each_day_after_them():
    """A hub that takes the old DOS POS's orders keeps the old POS's numbers on them, 1 to 900
    (docs/old-pos-orders.md). Its own orders are numbered from 901, so no number is out twice in a day."""
    at = [EVENING]
    store = OpStore(physical=lambda: at[0])
    count = numbers(store, after=lambda: 900)
    assert [count.next() for _ in range(3)] == [901, 902, 903]
    at[0] = CLOSES + HOUR  # the next day of service
    assert count.next() == 901


def test_started_again_such_a_hub_counts_on_from_its_own_numbers_and_not_from_the_other_s():
    at = [EVENING]
    store = OpStore(physical=lambda: at[0])
    early = EVENING - 1_800_000_000_000
    store.append([make_op("create", "old77", at=early, order_no=77, order_type="takeout")])
    assert numbers(store, after=lambda: 900).next() == 901  # the old POS's 77 moves nothing
    store.append([make_op("create", "own", at=early + 1, order_no=904, order_type="takeout")])
    assert numbers(store, after=lambda: 900).next() == 905  # its own 904 does
