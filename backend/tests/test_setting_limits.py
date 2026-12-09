"""Where one setting stands in for another, what fits the one fits the other.

Each part checks its own setting and keeps its own limits (docs/module-map.md, "Settings sit above what they
describe"). Two pairs of limits were one number while one module held every check, because one setting's
words are used as the other's. They are two numbers now, in two parts that do not import each other, so
these say what has to stay true of them.
"""

from __future__ import annotations

from pos.orders.delivery_fee import ORIGIN_MAX, clean_delivery_fee
from pos.printing.bill import BILL_LINE_MAX, BILL_LINES_MAX, clean_bill
from pos.restaurant import carried_over, clean_restaurant
from pos.shipday.setting import clean_shipday


def test_the_fullest_top_of_a_bill_can_be_kept_as_the_restaurants_details():
    # until the details are saved once, the top of the bill stands in for them, the first line as the name
    header = clean_bill({"header": ["x" * BILL_LINE_MAX] * BILL_LINES_MAX})["header"]
    was = carried_over(header)
    kept = clean_restaurant({"name": was.name, "address": list(was.address)})
    assert [kept["name"], *kept["address"]] == header


def test_the_longest_address_of_the_delivery_fee_can_be_what_shipday_is_told():
    # with no pickup address typed, Shipday is told the address deliveries are measured from
    origin = "1 " + "x" * (ORIGIN_MAX - 2)
    assert clean_delivery_fee({"origin": origin})["origin"] == origin
    assert clean_shipday({"pickup_address": origin})["pickup_address"] == origin
