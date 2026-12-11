"""What Shipday answers, read into what the hub tells a screen (`pos.shipday.read`): the names its pages
give, the odd values their own examples carry, and nothing guessed where a value is missing."""

from __future__ import annotations

import copy
import json
import re

import pytest

from pos import localtime
from pos.shipday.read import (
    BIGGEST,
    LATEST_MS,
    UNKNOWN,
    driver_of,
    minutes_of,
    moment,
    order_of,
    state_of,
    tracking_id,
)

from .fake import ELM, TOM, at, carrier, minutes_away, order


def test_an_order_is_read_with_its_customer_its_driver_its_times_and_its_money():
    raw = order(
        7001,
        "1270166229",
        state="PICKED_UP",
        driver=TOM,
        placed=at(18),
        assigned=at(18, 5),
        started=at(18, 10),
        picked_up=at(18, 20),
        wanted=at(18, 45),
        tracked="dGNrPTcwMDE",
    )
    read = order_of(raw)
    assert read == {
        "id": 7001,
        "number": "1270166229",
        "state": "PICKED_UP",
        "name": "Linda Chen",
        "address": ELM,
        "phone": "+17815550101",
        "driver": TOM,
        "placed_ms": at(18),
        "due_ms": at(18, 45),
        "assigned_ms": at(18, 5),
        "started_ms": at(18, 10),
        "picked_up_ms": at(18, 20),
        "arrived_ms": None,
        "delivered_ms": None,
        "eta_ms": None,
        "eta_said": "",
        "total": "42.75",
        "fee": "4.00",
        "tip": "5.00",
        "payment": "CREDIT_CARD",
        "items": 3,
        "note": "Side door",
        "tracking": "https://dispatch.shipday.com/trackingPage/dGNrPTcwMDE&lang=en",
        "scheduled": False,
    }


def test_what_the_pages_own_examples_leave_empty_reads_as_nothing():
    # the example on Shipday's page: no driver, a null id for one, no dishes, an empty time of arrival
    raw = order(7002, "88", eta="")
    raw.update({"assignedCarrierId": None, "orderItems": None, "costing": None, "trackingLink": None})
    read = order_of(raw)
    assert read is not None
    assert (read["driver"], read["items"], read["total"], read["tracking"], read["eta_ms"]) == (None, 0, None, "", None)
    # the words beside that example say -1 for no driver
    raw["assignedCarrierId"] = -1
    assert order_of(raw)["driver"] is None


def test_a_driver_named_only_by_id_is_kept_for_the_list_of_drivers_to_name():
    raw = order(7003, "89", state="NOT_ACCEPTED")
    raw["assignedCarrierId"] = 501
    assert order_of(raw)["driver"] == {"id": 501, "name": "", "phone": ""}


def test_something_without_shipday_s_own_id_is_no_order():
    raw = order(7004, "90")
    del raw["orderId"]
    assert order_of(raw) is None
    assert order_of({}) is None


@pytest.mark.parametrize(
    ("status", "state"),
    [
        ({"orderState": "STARTED"}, "STARTED"),
        ({"orderState": "already_delivered"}, "ALREADY_DELIVERED"),
        ("PICKED_UP", "PICKED_UP"),  # the query's flat word, should an order ever carry it so
        ({"orderState": "ACTIVE"}, UNKNOWN),  # a word for asking with, never where one order stands
        ({"orderState": "SOMETHING_NEW"}, UNKNOWN),
        ({}, UNKNOWN),
        (None, UNKNOWN),
    ],
)
def test_where_an_order_stands_is_shipday_s_own_word_or_unknown(status, state):
    assert state_of({"orderStatus": status}) == state


def test_a_time_without_a_zone_is_utc_and_counts_of_seconds_and_milliseconds_are_read_too():
    assert moment("2026-11-16T23:00:00") == at(18)
    assert moment("2026-11-16T23:00:00Z") == at(18)
    assert moment("2026-11-16T18:00:00-05:00") == at(18)
    assert moment(at(18)) == at(18)
    assert moment(at(18) // 1000) == at(18)
    assert moment(str(at(18))) == at(18)
    for nothing in ("", "   ", None, "soon", 0, -5, 12, True, float("nan")):
        assert moment(nothing) is None


def test_when_it_arrives_is_a_moment_where_it_reads_as_one_and_shipday_s_words_otherwise():
    assert order_of(order(1, "a", eta="2026-11-16T23:25:00"))["eta_ms"] == at(18, 25)
    assert order_of(order(1, "a", eta=at(18, 25)))["eta_ms"] == at(18, 25)
    # a time of day says no day and no zone: handed on as written
    told = order_of(order(1, "a", eta="18:25"))
    assert (told["eta_ms"], told["eta_said"]) == (None, "18:25")
    told = order_of(order(1, "a", eta="12 min"))
    assert (told["eta_ms"], told["eta_said"]) == (None, "12 min")
    assert len(order_of(order(1, "a", eta="x" * 500))["eta_said"]) == 30


def test_the_time_it_is_wanted_for_needs_both_its_day_and_its_time():
    raw = order(1, "a", wanted=at(19, 30))
    assert order_of(raw)["due_ms"] == at(19, 30)
    raw["activityLog"]["expectedDeliveryTime"] = "00:30"  # hh:mm, as one page says
    raw["activityLog"]["expectedDeliveryDate"] = "2026-11-17"
    assert order_of(raw)["due_ms"] == at(19, 30)
    raw["activityLog"]["expectedDeliveryDate"] = None
    assert order_of(raw)["due_ms"] is None
    raw["activityLog"] = None
    assert order_of(raw)["due_ms"] is None and order_of(raw)["placed_ms"] is None


def test_what_a_customer_wrote_is_one_line_of_a_bounded_length():
    raw = order(1, "a", name="Linda\n\x07Chen " + "x" * 300)
    raw["deliveryInstruction"] = "ring\ttwice\r\nthen wait " + "y" * 500
    read = order_of(raw)
    assert read["name"].startswith("Linda Chen xxx") and len(read["name"]) == 80
    assert read["note"].startswith("ring twice then wait") and len(read["note"]) == 200


def test_a_tracking_link_that_is_no_https_address_is_not_handed_on():
    raw = order(1, "a")
    for link in ("javascript:alert(1)", "http://dispatch.shipday.com/t/abc", 17, ""):
        raw["trackingLink"] = link
        assert order_of(raw)["tracking"] == ""


def test_a_driver_is_read_with_whether_they_are_on_shift_and_never_with_where_they_are():
    read = driver_of(carrier(TOM, on_shift=True))
    assert read == {**TOM, "on_shift": True, "active": True}
    assert driver_of(carrier(TOM, on_shift=False, active=False)) == {**TOM, "on_shift": False, "active": False}
    assert driver_of({"name": "nobody"}) is None
    # a driver without a name goes by their code name
    assert driver_of({**carrier(TOM), "name": "", "codeName": "T-7"})["name"] == "T-7"


def test_minutes_away_are_read_where_shipday_has_a_figure_and_are_none_where_it_has_not():
    assert minutes_of(minutes_away(12)) == 12
    assert minutes_of(minutes_away(11.2)) == 12, "rounded up: better early than late"
    assert minutes_of(minutes_away("INF")) is None
    only_text = minutes_away(9)
    only_text["dynamicData"]["detailEta"] = None
    assert minutes_of(only_text) == 9
    for nothing in ({}, {"dynamicData": None}, {"dynamicData": {"estimatedTimeInMinutes": "soon"}}):
        assert minutes_of(nothing) is None
    assert minutes_of(minutes_away(100_000)) is None, "no drive takes ten weeks"


def test_the_tracking_page_s_id_is_read_off_the_customer_s_link():
    assert tracking_id("https://dispatch.shipday.com/trackingPage/dGNrPTcwMDE&lang=en") == "dGNrPTcwMDE"
    assert tracking_id("https://dispatch.shipday.com/trackingPage/dGNrPTcwMDE") == "dGNrPTcwMDE"
    assert tracking_id("https://example.com/track?lang=en&trackingId=abc123XYZ") == "abc123XYZ"
    assert tracking_id("https://dispatch.shipday.com/") is None
    assert tracking_id("") is None


# --- nothing a row holds makes the reading raise (the audit of 2026-12-10, fourth pass, finding 2) -----------

HALF = "\ud83d"  # the first half of an emoji, as a text cut through one ends
ODD = (
    None,
    True,
    [],
    {},
    -1,
    "²",  # str.isdigit says yes, int says no
    "--5",
    "٣",
    "9" * 4000,
    10**400,  # a whole number JSON carries and no float holds
    1e30,
    float("inf"),
    float("nan"),
    99999999999999999,
    "99999999999999999",
    "1e999999999",
    "9999-12-31T23:59:59",
    "0001-01-01T00:00:00+23:59",
    f"Tom{HALF}",
    "Tom\x00 Reyes",
    f"https://dispatch.example/track{HALF}",
)
"""What JSON can put where Shipday's pages say a number, a time, an amount or a word."""


def _each_odd(row: dict):
    """The row once for each of its values, at any depth, replaced by each odd thing."""

    def places(holder, path=()):
        for key in holder if isinstance(holder, dict) else range(len(holder)):
            yield (*path, key)
            if isinstance(holder[key], dict | list):
                yield from places(holder[key], (*path, key))

    for path in list(places(row)):
        for odd in ODD:
            changed = copy.deepcopy(row)
            holder = changed
            for key in path[:-1]:
                holder = holder[key]
            holder[path[-1]] = odd
            yield path, odd, changed


def _keepable(read: dict) -> None:
    """What was read can be written as an answer and kept by PostgreSQL, and its moments have a day."""
    text = json.dumps(read, ensure_ascii=False, allow_nan=False)
    text.encode("utf-8")  # no half of a pair
    assert "\x00" not in text and "\\u0000" not in text
    assert -BIGGEST <= read["id"] <= BIGGEST
    for name, value in read.items():
        if name.endswith("_ms") and value is not None:
            assert 0 < value <= LATEST_MS, (name, value)
            localtime.service_day_of(value)
        if name in ("total", "fee", "tip") and value is not None:
            assert re.fullmatch(r"-?\d{1,9}\.\d\d", value), (name, value)


def test_no_value_json_can_hold_makes_the_reading_of_an_order_raise():
    whole = order(7001, "S-77", state="PICKED_UP", driver=TOM, picked_up=at(18, 20), wanted=at(18, 45), tracked="t1")
    tried = 0
    for path, odd, raw in _each_odd(whole):
        read = order_of(raw)
        if read is not None:
            try:
                _keepable(read)
            except Exception as err:
                raise AssertionError(f"{path} = {odd!r:.40}: {type(err).__name__}: {err}") from err
        tried += 1
    assert tried > 1000


def test_no_value_json_can_hold_makes_the_reading_of_a_driver_or_of_the_minutes_raise():
    for _path, _odd, raw in _each_odd(carrier(TOM)):
        read = driver_of(raw)
        if read is not None:
            _keepable(read)
    for _path, _odd, raw in _each_odd(minutes_away(12)):
        minutes = minutes_of(raw)
        assert minutes is None or (type(minutes) is int and 0 <= minutes <= 24 * 60)


@pytest.mark.parametrize(
    ("reads", "value"),
    [
        ("orderId", "²"),
        ("orderId", "--5"),
        ("orderId", "9" * 4000),
        ("orderId", 2**63),
        ("orderId", 1e300),
    ],
)
def test_an_id_that_is_no_whole_number_the_hub_can_keep_is_no_order(reads, value):
    assert order_of({**order(7001, "S-77"), reads: value}) is None


def test_a_moment_is_one_of_this_century_or_none():
    assert moment("²") is None  # raised: str.isdigit said yes
    assert moment(99999999999999999) is None  # was handed on, and no day of service could be found for it
    assert moment("99999999999999999") is None
    assert moment("9999-12-31T23:59:59") is None
    assert moment("1969-12-31T23:59:59") is None
    assert moment(10**400) is None and moment(float("inf")) is None and moment(float("nan")) is None
    assert moment("2099-12-31T23:59:59") == 4_102_444_799_000  # the last second that is one
    wanted = {"expectedDeliveryDate": "9999-12-31", "expectedDeliveryTime": "23:59:59"}
    assert order_of({**order(7001, "S-77"), "activityLog": wanted})["due_ms"] is None


def test_an_amount_no_delivery_comes_to_is_none():
    def total(value):
        return order_of({**order(7001, "S-77"), "costing": {"totalCost": value}})["total"]

    assert total(1e30) is None  # raised: thirty digits to the cent
    assert total("1e999999999") is None and total("-1e999999999") is None and total(10**400) is None
    assert total("NaN") is None and total(float("inf")) is None
    assert total("999999999.99") == "999999999.99" and total(1_000_000_000) is None
    assert total("1e-999999999") == "0.00" and total(42.75) == "42.75"


def test_half_of_an_emoji_and_what_cannot_be_printed_is_in_no_line():
    raw = order(7001, f"S-77{HALF}", name=f"Raj{HALF} P.", address=f"4 Oak{HALF} Road", driver=TOM)
    raw["assignedCarrier"]["name"] = f"Tom Reyes {HALF}"
    raw["deliveryInstruction"] = f"Side​ door ring {HALF}twice \U0001f600"
    raw["etaTime"] = f"soon{HALF}"
    read = order_of(raw)
    assert (read["number"], read["name"], read["address"]) == ("S-77", "Raj P.", "4 Oak Road")
    assert read["driver"]["name"] == "Tom Reyes" and read["eta_said"] == "soon"
    assert read["note"] == "Side door ring twice"  # the emoji went as before: a kitchen printer has none
    assert driver_of({**carrier(TOM), "name": f"Tom{HALF}", "phoneNumber": f"+1781{HALF}5550150"}) == {
        **TOM,
        "name": "Tom",
        "phone": "+1781 5550150",
        "on_shift": True,
        "active": True,
    }
    assert order_of(order(7001, "S-77", name="José 左宗 O'Neil-Ñandú"))["name"] == "José 左宗 O'Neil-Ñandú"


def test_a_tracking_link_with_something_unprintable_in_it_is_not_handed_on():
    for link in (f"https://dispatch.example/track{HALF}", "https://dispatch.example/a\nb", "https://x.example/\x00"):
        assert order_of({**order(7001, "S-77"), "trackingLink": link})["tracking"] == ""
    assert order_of({**order(7001, "S-77"), "trackingLink": " https://x.example/t?id=abc def "})["tracking"] == (
        "https://x.example/t?id=abc def"
    )
