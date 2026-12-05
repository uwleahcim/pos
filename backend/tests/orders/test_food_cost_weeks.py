"""The food cost week after week (docs/food-cost-aim.md, "Week after week").

`GET /reports/dishes/weeks` says the last eight spans of seven whole days before today, the newest first, each
as `GET /reports/dishes` reads those seven days beside the seven before them, without its list of dishes. So
a manager who changed a price or a portion sees in the weeks after it whether it worked. Nothing is reckoned
anew: a week is the list's own reading of its days, and these tests hold it to that. Asked for one dish
(`?dish=` and its code), each week also has that dish's own row of the list (docs/dishes-sold.md, "A dish
week after week"), and with it what one of the dish sold for in that week (`each`). A dish with sizes says
each size by itself in every week (`sizes` of that row, "Each size week after week"): the same sizes in the
same order in all of them, each with what one of that size sold for.
"""

from __future__ import annotations

from dataclasses import replace
from datetime import date, datetime, timedelta

import pytest

from pos import localtime
from pos.menu.defs import Definitions
from pos.menu.service import load_definitions
from pos.orders.dishes import WEEK_DAYS, WEEKS, food_cost_weeks, sizes_said, weeks_before
from pos.orders.sales import Sale, sale_of

from .test_cost_per_dish import QUART, catalog, hub, type_costs
from .test_day import DSN, Hub, at
from .test_dishes import GTC, dishes
from .test_food_cost_aim import BAR, aiming, bar_and_kitchen, session
from .test_push_or_fix import APPS, DRAFT, night

NOT_OF_A_WEEK = ("dishes", "max_days", "now_ms")
"""What `GET /reports/dishes` answers that a week does not carry: the dishes themselves, and what is said
once for the whole answer."""
COST_KEYS = ("cost", "costed_count", "costed_amount", "left", "cost_percent")
OF_A_WHOLE = ("whole", "apart", "rest")
"""What a category says only of its dishes together against their number (docs/food-cost-aim.md)."""


def noon(day: date, hour: int = 12) -> int:
    """That hour of that day on the restaurant's own clock, as wall-clock milliseconds."""
    return int(datetime(day.year, day.month, day.day, hour, tzinfo=localtime.zone()).timestamp() * 1000)


def read_on(h: Hub, day: date, hour: int = 12) -> Hub:
    h.now = noon(day, hour)
    return h


def answer(h: Hub, headers: dict[str, str] | None = None) -> dict:
    got = h.c.get("/reports/dishes/weeks", headers=headers or h.manager())
    assert got.status_code == 200, got.text
    return got.json()


def weeks(h: Hub) -> list[dict]:
    return answer(h)["weeks"]


def days(week: dict) -> tuple[str, str]:
    return week["span"]["first"], week["span"]["last"]


def as_the_list_reads(h: Hub, first: str, last: str) -> dict:
    """Dishes sold for those days, without what a week does not carry."""
    return {key: value for key, value in dishes(h, first, last).items() if key not in NOT_OF_A_WEEK}


def its(week: dict, code: str) -> dict:
    return next(row for row in week["categories"] if row["code"] == code)


def four_weeks() -> Hub:
    """`bar_and_kitchen`'s Monday the 16th, and nights on the days where one week ends and the next begins as
    they are read on Tuesday the 17th: the 10th (the first day of the newest week), the 9th (the last of the
    week before it), the 3rd (its first) and the 2nd."""
    h = bar_and_kitchen()
    night(h, "n10", day=10, wings=4, beer=2)
    night(h, "n9", day=9, spring=8, draft=6)
    night(h, "n3", day=3, eggroll=6, pupu=2)
    night(h, "n2", day=2, draft=20, wings=1)
    return h


TUESDAY = date(2026, 11, 17)


# --- the days -----------------------------------------------------------------------------------------------


def test_the_weeks_are_seven_whole_days_each_the_newest_first_and_end_the_day_before():
    spans = weeks_before(TUESDAY)
    assert len(spans) == WEEKS == 8
    assert spans[0] == (date(2026, 11, 10), date(2026, 11, 16))  # the app's "7 days" on that Tuesday
    assert spans[1] == (date(2026, 11, 3), date(2026, 11, 9))
    assert spans[-1] == (date(2026, 9, 22), date(2026, 9, 28))
    for first, last in spans:
        assert (last - first).days + 1 == WEEK_DAYS == 7
    # none has today in it, and each ends the day before the one above it begins: no day twice, none left out
    assert all(last < TUESDAY for _, last in spans)
    for (first, _), (_, last_before) in zip(spans, spans[1:], strict=False):
        assert last_before == first - timedelta(days=1)
    # as many as asked for, and the same days whichever way they are asked
    assert weeks_before(TUESDAY, 3) == spans[:3]
    assert weeks_before(TUESDAY, 0) == []


def test_the_hub_says_eight_weeks_the_newest_first():
    h = read_on(aiming(four_weeks(), 30, {"sides": 20}), TUESDAY)
    cursor = h.store.cursor
    said = answer(h)
    assert set(said) == {"weeks", "now_ms"} and said["now_ms"] == h.now
    assert [days(week) for week in said["weeks"]] == [
        (first.isoformat(), last.isoformat()) for first, last in weeks_before(TUESDAY)
    ]
    assert h.store.cursor == cursor  # reading changes nothing
    # every one of those days is over
    assert not any(week["span"]["running"] or week["before"]["running"] for week in said["weeks"])


# --- a week is the list's own reading of its days ---------------------------------------------------------------


def test_each_week_is_dishes_sold_read_for_its_seven_days_without_the_dishes():
    h = read_on(aiming(four_weeks(), 30, {"sides": 20}), TUESDAY)
    said = weeks(h)
    for week in said:
        assert week == as_the_list_reads(h, *days(week))
        assert "dishes" not in week
    newest, before, third = said[0], said[1], said[2]
    # the Monday and the Tuesday before it: 61.75 of the 218.20 everything sold for
    assert (newest["span"]["count"], newest["span"]["cost_percent"]) == (34, "28.3")
    # the appetizers (42.25 of 151.20) are held to their own 20 and the bar (19.50 of 67.00) to the location's 30
    whole = its(newest, "sides")["whole"]
    assert (whole["aim_percent"], whole["over_by"], whole["place"]) == (20, "12.01", 1)
    assert [(dish["name"], dish["over_by"]) for dish in whole["over_from"]] == [
        ("Chicken wings", "7.10"),
        ("Spring roll", "6.30"),
        ("Pu Pu Platter", "0.61"),
    ]
    assert its(newest, "beer")["whole"] == {"aim_percent": 30, "place": 2}
    # the week before it: the 9th and the 3rd, and not the 10th or the 2nd
    assert (before["span"]["count"], before["span"]["amount"]) == (22, "122.90")
    assert (third["span"]["count"], third["span"]["amount"]) == (21, "148.95")
    # nothing sold in the five weeks before those: they are there all the same, and say no food cost
    for week in said[3:]:
        assert week["span"]["count"] == 0 and not any(key in week["span"] for key in COST_KEYS)
        assert all("whole" not in row for row in week["categories"])


def test_a_week_stands_beside_the_week_under_it():
    h = read_on(aiming(four_weeks(), 30, {}), TUESDAY)
    said = weeks(h)
    for week, under in zip(said, said[1:], strict=False):
        assert days(under) == (week["before"]["first"], week["before"]["last"])
        assert {key: week["before"].get(key) for key in ("count", "amount", *COST_KEYS)} == {
            key: under["span"].get(key) for key in ("count", "amount", *COST_KEYS)
        }
        for row in week["categories"]:
            was = its(under, row["code"])
            assert (row["before_count"], row["before_amount"]) == (was["count"], was["amount"])
            assert row.get("before_cost_percent") == was.get("cost_percent")


def test_the_oldest_week_is_held_beside_the_seven_days_before_it():
    # read on New Year's Day: the 9th is in the oldest of the eight weeks, and the 2nd and the 3rd are in
    # the seven days before that, which are no week of their own
    h = read_on(aiming(four_weeks(), 30, {}), date(2027, 1, 1))
    said = weeks(h)
    oldest = said[-1]
    assert days(oldest) == ("2026-11-06", "2026-11-12")
    assert (oldest["before"]["first"], oldest["before"]["last"]) == ("2026-10-30", "2026-11-05")
    assert oldest == as_the_list_reads(h, *days(oldest))
    assert (oldest["span"]["count"], oldest["before"]["count"]) == (20, 29)
    assert oldest["before"]["cost_percent"] == as_the_list_reads(h, "2026-10-30", "2026-11-05")["span"]["cost_percent"]
    # the Monday the 16th is in the week above it, and the six newest weeks sold nothing
    assert said[-2]["span"]["count"] == 28
    assert [week["span"]["count"] for week in said[:6]] == [0] * 6
    # a week later the 2nd and the 3rd are older than anything read, and the 9th is only held beside
    said = weeks(read_on(h, date(2027, 1, 8)))
    assert days(said[-1]) == ("2026-11-13", "2026-11-19")
    assert (said[-1]["span"]["count"], said[-1]["before"]["count"]) == (28, 20)
    assert said[-1] == as_the_list_reads(h, *days(said[-1]))


# --- which days count -----------------------------------------------------------------------------------------


def test_today_s_own_dishes_play_no_part_and_one_in_the_morning_is_still_last_night():
    h = read_on(aiming(four_weeks(), 30, {}), TUESDAY)
    said = weeks(h)
    night(h, "t1", day=17, draft=40)
    assert weeks(read_on(h, TUESDAY, 21)) == said
    # one in the morning is still Tuesday's service
    h.now = at(1, day=18)
    assert weeks(h) == said
    # on Wednesday the forty pints are in the newest week, and the 10th has gone to the week under it
    wednesday = weeks(read_on(h, date(2026, 11, 18)))
    assert days(wednesday[0]) == ("2026-11-11", "2026-11-17")
    assert wednesday[0]["span"]["count"] == 28 + 40
    assert days(wednesday[1]) == ("2026-11-04", "2026-11-10")
    assert wednesday[1]["span"]["count"] == 6 + 14
    for week in wednesday:
        assert week == as_the_list_reads(h, *days(week))


def test_every_day_of_a_week_counts_in_that_week_and_in_no_other():
    # a night on each of the seven days of one week and on the two days at either side of it
    h = type_costs(hub(), APPS | BAR)
    for day in range(2, 11):
        night(h, f"d{day}", day=day, eggroll=day)
    said = weeks(read_on(aiming(h, 30, {}), date(2026, 11, 10)))
    assert days(said[0]) == ("2026-11-03", "2026-11-09")
    assert said[0]["span"]["count"] == sum(range(3, 10))  # the 3rd to the 9th
    assert days(said[1]) == ("2026-10-27", "2026-11-02")
    assert said[1]["span"]["count"] == 2  # the 2nd alone; the 10th is today
    assert [week["span"]["count"] for week in said[2:]] == [0] * 6
    for week in said:
        assert week == as_the_list_reads(h, *days(week))


# --- with and without a number ----------------------------------------------------------------------------------


def test_with_no_number_the_weeks_say_the_food_cost_and_hold_nothing_to_it():
    h = read_on(four_weeks(), TUESDAY)
    said = weeks(h)
    assert "aim_percent" not in said[0] and said[0]["span"]["cost_percent"] == "28.3"
    assert all("whole" not in row and "aim_percent" not in row for week in said for row in week["categories"])
    assert its(said[0], "sides")["cost_percent"] == "27.9"
    # the location's number, and then one for a category alone
    assert weeks(aiming(h, 30, {}))[0]["aim_percent"] == 30
    alone = weeks(aiming(h, None, {"beer": 15}))
    assert "aim_percent" not in alone[0] and its(alone[0], "beer")["aim_percent"] == 15
    assert "whole" in its(alone[0], "beer") and "whole" not in its(alone[0], "sides")
    # a number changes no figure of any week: only what is held to it
    for week, plain in zip(weeks(aiming(h, 30, {"sides": 20})), said, strict=True):
        assert week["span"] == plain["span"] and week["before"] == plain["before"]


def test_with_no_cost_typed_the_weeks_say_what_was_sold_and_no_food_cost():
    h = read_on(aiming(night(hub(), eggroll=10, draft=4), 30, {}), TUESDAY)
    said = weeks(h)
    assert (said[0]["span"]["count"], said[0]["span"]["amount"]) == (14, "63.00")
    assert not any(key in said[0]["span"] for key in COST_KEYS)
    assert all("whole" not in row for row in said[0]["categories"])


# --- one dish ---------------------------------------------------------------------------------------------------


def of_dish(h: Hub, code: str) -> dict:
    """The weeks asked for one dish of the menu."""
    got = h.c.get("/reports/dishes/weeks", params={"dish": code}, headers=h.manager())
    assert got.status_code == 200, got.text
    return got.json()


def its_row(week: dict) -> dict:
    """The one row a week has of the dish asked for."""
    (row,) = week["dishes"]
    return row


ONLY_OF_A_WEEK = ("each", "variant")
"""What a week says of a dish or of a size that the list does not: what one sold for, and which size it is."""


def as_listed(row: dict) -> dict:
    """A week's row of a dish without what only a week says of it: what one sold for, and of its sizes the
    ones the list has no row for, which sold none in the week and none in the week before."""
    listed = {key: value for key, value in row.items() if key not in ONLY_OF_A_WEEK}
    listed["sizes"] = [
        {key: value for key, value in size.items() if key not in ONLY_OF_A_WEEK}
        for size in row["sizes"]
        if size["count"] or size["before_count"]
    ]
    return listed


def edit(h: Hub, kind: str, key: str, **changed: object) -> Hub:
    """What the menu editor sends when a manager changes a dish or a size of the menu."""
    read = catalog(h)
    rows = {row["key"]: {k: value for k, value in row.items() if k != "key"} for row in read["catalog"][kind]}
    change = {"kind": kind, "op": "put", "data": rows[key] | changed}
    saved = h.c.post(
        "/admin/menu/changes", json={"changes": [change], "revision": read["revision"]}, headers=h.manager()
    )
    assert saved.status_code == 200, saved.text
    return h


def reprice(h: Hub, variant: str, price: str) -> Hub:
    """A manager changes the price of a size."""
    return edit(h, "variant", variant, base_price=price)


def test_one_dish_week_after_week_is_its_own_row_of_each_week_as_dishes_sold_writes_it():
    h = read_on(aiming(four_weeks(), 30, {"sides": 20}), TUESDAY)
    got = of_dish(h, "WINGS")
    # the answer says the dish back: a hub from before it would not, and the app tells by that
    assert set(got) == {"weeks", "dish", "sizes", "now_ms"} and got["dish"] == "WINGS"
    # (wings come in one size: there are none to tell apart, in the answer and in every week)
    assert got["sizes"] == [] and all(its_row(week)["sizes"] == [] for week in got["weeks"])
    assert [days(week) for week in got["weeks"]] == [days(week) for week in weeks(h)]
    for week in got["weeks"]:
        listed = dishes(h, *days(week))
        # the dish's row is the list's own, and nothing else of the list comes with it
        assert [as_listed(row) for row in week["dishes"]] == [row for row in listed["dishes"] if row["item"] == "WINGS"]
        assert len(week["dishes"]) == 1
        # (what one sold for is said of a dish's week only: the list answers as it did)
        assert all("each" not in row for row in listed["dishes"])
        # and the rest of the week is what it is without a dish asked for
        assert {key: value for key, value in week.items() if key != "dishes"} == as_the_list_reads(h, *days(week))
    newest, before, third = (its_row(week) for week in got["weeks"][:3])
    # six on the 16th and four on the 10th, at 8.95 and 2.50 to make: 25.00 of 89.50
    assert (newest["name"], newest["count"], newest["amount"]) == ("Chicken wings", 10, "89.50")
    assert (newest["cost"], newest["cost_percent"]) == ("25.00", "27.9")
    # held to the appetizers' own 20, and over it
    assert (newest["over_aim"], newest["aim_percent"]) == (True, 20)
    # none in the week before that (the 9th and the 3rd), and it is a row all the same: beside the one of the 2nd
    assert (before["count"], before["amount"], before["before_count"]) == (0, "0.00", 1)
    # (it says a cost only because the week beside it has one: it has no food cost of its own, and no mark)
    assert before["cost_percent"] is None and before["before_cost_percent"] == "27.9" and "over_aim" not in before
    assert (newest["before_count"], third["count"], third["amount"], third["cost_percent"]) == (0, 1, "8.95", "27.9")
    # and in the five weeks before those the menu had it and nobody ordered it
    assert [its_row(week)["count"] for week in got["weeks"][3:]] == [0, 0, 0, 0, 0]
    assert all("cost_percent" not in its_row(week) for week in got["weeks"][3:])
    # what one sold for: 8.95 where any sold, and nothing said of a week without a sale
    assert [its_row(week).get("each") for week in got["weeks"]] == ["8.95", None, "8.95", None, None, None, None, None]
    assert all("each" in its_row(week) for week in got["weeks"] if its_row(week)["count"])
    assert all("each" not in its_row(week) for week in got["weeks"] if not its_row(week)["count"])


def test_a_dishs_weeks_say_what_one_sold_for_so_a_price_that_changed_shows():
    # six wings on the 16th at 8.95; two on the 2nd and three on the 9th at 8.95 as well
    h = night(night(bar_and_kitchen(), "n2", day=2, wings=2), "n9", day=9, wings=3)
    reprice(h, "WINGS:6pc", "9.95")
    # then, at the new price: four on the 10th (the week of the six) and one on the 1st (the week of the two)
    night(night(h, "n10", day=10, wings=4), "n1", day=1, wings=1)
    got = of_dish(read_on(h, TUESDAY), "WINGS")
    said = [(its_row(week)["count"], its_row(week)["amount"], its_row(week).get("each")) for week in got["weeks"][:4]]
    assert said == [
        (10, "93.50", "9.35"),  # six at the old price and four at the new: 93.50 over ten
        (3, "26.85", "8.95"),  # all at the old one
        (3, "27.85", "9.28"),  # 27.85 over three is 9.2833: to the cent
        (0, "0.00", None),
    ]
    # a half cent goes up: two egg rolls in a week, one at 3.44 and one at 3.45, are 6.89, and one is 3.445
    night(reprice(h, "EGGROLL:regular", "3.44"), "e8", day=8, eggroll=1)
    night(reprice(h, "EGGROLL:regular", "3.45"), "e7", day=7, eggroll=1)
    row = its_row(of_dish(read_on(h, TUESDAY), "EGGROLL")["weeks"][1])
    assert (row["count"], row["amount"], row["each"]) == (2, "6.89", "3.45")


def test_what_one_sold_for_is_of_all_that_sold_every_size_and_with_a_cost_or_without():
    # four pints of draft at 7.00 on the 16th, with a cost; and a pitcher at 22.00 on the 10th, with none typed
    h = bar_and_kitchen()
    h.table("p10", at(18, day=10), table="4")
    h.ring("p10", "L0", {"variant_id": "DRAFT:pitcher", "entry_id": "dinner:B2"}, at(18, 1, day=10))
    row = its_row(of_dish(read_on(aiming(h, 30, {}), TUESDAY), "DRAFT")["weeks"][0])
    # 50.00 over five, the pitcher among them
    assert (row["count"], row["amount"], row["each"]) == (5, "50.00", "10.00")
    # the mark is of the four with a cost, which sold at 7.00: another figure, and the row says both
    assert (row["costed_count"], row["over_aim"], row["sold_each"]) == (4, True, "7.00")


# --- each size week after week ----------------------------------------------------------------------------------

PITCHER = {"variant_id": "DRAFT:pitcher", "entry_id": "dinner:B2"}  # 22.00; a pint is 7.00
CHICKEN = {"GTC:pint": "4.00", "GTC:quart": "7.00"}  # of 13.95 and of 24.95: 28.7% and 28.1%


def a_table(h: Hub, order_id: str, day: int, *sold: tuple[dict, int]) -> Hub:
    """One table that evening with so many of each size, in the order given."""
    h.table(order_id, at(18, day=day), table="4")
    for n, (what, qty) in enumerate(sold):
        h.ring(order_id, f"L{n}", what, at(18, n + 1, day=day), qty=qty)
    return h


def chicken_weeks() -> Hub:
    """General Tso's chicken over three weeks, as they are read on Tuesday the 17th. Four pints on the 2nd;
    two pints and two quarts on the 9th; then the pint goes from 13.95 to 14.95, and three pints and a quart
    sell on the 10th. The menu has a third size, the lunch one, and nobody orders it."""
    h = type_costs(hub(), CHICKEN)
    a_table(h, "g2", 2, (GTC, 4))
    a_table(h, "g9", 9, (GTC, 2), (QUART, 2))
    reprice(h, "GTC:pint", "14.95")
    return a_table(h, "g10", 10, (GTC, 3), (QUART, 1))


def size(week: dict, variant: str) -> dict:
    """The row a week has of one size of the dish asked for."""
    return next(row for row in its_row(week)["sizes"] if row["variant"] == variant)


def sold_as(row: dict) -> tuple:
    return (row["count"], row["amount"], row.get("each"))


def test_a_dish_with_sizes_says_each_size_by_itself_in_every_week():
    got = of_dish(read_on(chicken_weeks(), TUESDAY), "GTC")
    # the answer names the sizes once, in the order the menu has them: every size the menu has of the dish
    assert got["sizes"] == [
        {"variant": "GTC:pint", "name": "Pint"},
        {"variant": "GTC:quart", "name": "Quart"},
        {"variant": "GTC:lunch", "name": "Lunch"},
    ]
    # and every week has those sizes in that order, also a week none of a size sold and a week nothing did
    for week in got["weeks"]:
        assert [(row["variant"], row["name"]) for row in its_row(week)["sizes"]] == [
            (one["variant"], one["name"]) for one in got["sizes"]
        ]
    newest, before, third, fourth = got["weeks"][:4]
    # the dish as a whole: what one sold for goes from 13.95 to 19.45 with no price changed, only quarts sold
    assert [sold_as(its_row(week)) for week in got["weeks"][:4]] == [
        (4, "69.80", "17.45"),
        (4, "77.80", "19.45"),
        (4, "55.80", "13.95"),
        (0, "0.00", None),
    ]
    # size by size the price is the price: a pint 13.95 until it went to 14.95, a quart 24.95 all along
    assert [sold_as(size(week, "GTC:pint")) for week in got["weeks"][:4]] == [
        (3, "44.85", "14.95"),
        (2, "27.90", "13.95"),
        (4, "55.80", "13.95"),
        (0, "0.00", None),
    ]
    assert [sold_as(size(week, "GTC:quart")) for week in got["weeks"][:4]] == [
        (1, "24.95", "24.95"),
        (2, "49.90", "24.95"),
        (0, "0.00", None),
        (0, "0.00", None),
    ]
    # a size none of which sold says no price, in any week: a row that says how many, and no more
    for week in got["weeks"]:
        for row in its_row(week)["sizes"]:
            assert ("each" in row) == (row["count"] > 0), row
    assert all(sold_as(size(week, "GTC:lunch")) == (0, "0.00", None) for week in got["weeks"])
    assert set(size(fourth, "GTC:pint")) == {"variant", "name", "count", "amount", "before_count", "before_amount"}
    # each size beside itself the week before, as a dish is
    assert (size(newest, "GTC:pint")["before_count"], size(newest, "GTC:quart")["before_count"]) == (2, 2)
    assert (size(before, "GTC:pint")["before_count"], size(before, "GTC:quart")["before_count"]) == (4, 0)
    assert size(third, "GTC:quart")["before_count"] == 0


def test_the_sizes_of_a_week_add_up_to_the_dish_and_are_the_lists_own():
    h = read_on(aiming(chicken_weeks(), 27, {}), TUESDAY)
    got = of_dish(h, "GTC")
    for week in got["weeks"]:
        row = its_row(week)
        for key in ("count", "before_count", "costed_count", "before_costed_count"):
            assert sum(one.get(key, 0) for one in row["sizes"]) == row.get(key, 0), key
        for key in ("amount", "before_amount", "cost", "before_cost"):
            assert sum(float(one.get(key, "0")) for one in row["sizes"]) == pytest.approx(float(row.get(key, "0"))), key
        # the dish's row and the rows of the sizes that sold are what Dishes sold says for those seven days
        (listed,) = (one for one in dishes(h, *days(week))["dishes"] if one["item"] == "GTC")
        assert as_listed(row) == listed
        # (the list itself says neither: it answers as it did)
        assert all("variant" not in one and "each" not in one for one in listed["sizes"])
        # and the rest of the week is what it is with no dish asked for
        assert {key: value for key, value in week.items() if key != "dishes"} == as_the_list_reads(h, *days(week))


def test_each_size_has_its_own_food_cost_and_is_held_to_the_number_by_itself():
    got = of_dish(read_on(aiming(chicken_weeks(), 27, {}), TUESDAY), "GTC")
    newest, before = got["weeks"][:2]
    # the pint at 14.95 is within 27 (4.00 of it: 26.8%); at 13.95 the week before it was over (28.7%)
    pint = size(newest, "GTC:pint")
    assert (pint["cost"], pint["cost_percent"], pint["before_cost_percent"]) == ("12.00", "26.8", "28.7")
    assert "over_aim" not in pint
    was = size(before, "GTC:pint")
    assert (was["cost_percent"], was["over_aim"], was["sold_each"], was["aim_each"]) == ("28.7", True, "13.95", "14.82")
    # the quart is over in both (7.00 of 24.95: 28.1%), and what would meet the number is its own figure
    for week in (newest, before):
        quart = size(week, "GTC:quart")
        assert (quart["cost_percent"], quart["over_aim"], quart["sold_each"], quart["aim_each"]) == (
            "28.1",
            True,
            "24.95",
            "25.93",
        )
    # a size with no cost typed says none, and what one sold for all the same
    h = bar_and_kitchen()
    a_table(h, "p10", 10, (PITCHER, 1), (DRAFT, 2))
    draft = of_dish(read_on(aiming(h, 30, {}), TUESDAY), "DRAFT")
    assert draft["sizes"] == [
        {"variant": "DRAFT:pint", "name": "Pint"},
        {"variant": "DRAFT:pitcher", "name": "Pitcher"},
    ]
    pitcher, pint = size(draft["weeks"][0], "DRAFT:pitcher"), size(draft["weeks"][0], "DRAFT:pint")
    assert sold_as(pitcher) == (1, "22.00", "22.00") and "cost" not in pitcher and "over_aim" not in pitcher
    # six pints at 7.00 and 3.00 to pour: over 30, and the mark is the pint's own
    assert sold_as(pint) == (6, "42.00", "7.00")
    assert (pint["cost_percent"], pint["over_aim"], pint["sold_each"]) == ("42.9", True, "7.00")
    # with no number nothing is held to one, and every other figure is the same
    plain = of_dish(read_on(chicken_weeks(), TUESDAY), "GTC")
    for marked, bare in zip(got["weeks"], plain["weeks"], strict=True):
        for held, row in zip(its_row(marked)["sizes"], its_row(bare)["sizes"], strict=True):
            assert "over_aim" not in row and {key: held[key] for key in row} == row


def the_sales(h: Hub) -> list[Sale]:
    """Every order in the log as the reports read it."""
    state = h.c.app.state
    states = [h.store.view(o) for o in h.store.order_ids()]
    return [sale for sale in (sale_of(one, state.taxes, state.pricing) for one in states) if sale is not None]


def straight_weeks(h: Hub, defs: Definitions, dish: str, sales: list[Sale] | None = None) -> list[dict]:
    """A dish's weeks reckoned straight from every order in the log (or from `sales`), with the menu as given."""
    sold = the_sales(h) if sales is None else sales
    return food_cost_weeks(sold, TUESDAY, defs=defs, now_ms=noon(TUESDAY), dish=dish)


PINT_NAMED = {"variant": "GTC:pint", "name": "Pint"}
QUART_NAMED = {"variant": "GTC:quart", "name": "Quart"}
LUNCH_NAMED = {"variant": "GTC:lunch", "name": "Lunch"}


def test_a_size_the_menu_has_no_more_keeps_its_weeks_under_the_name_it_sold_by():
    h = chicken_weeks()
    today = load_definitions("restaurant")
    del today.variants["GTC:quart"]
    del today.variants["GTC:lunch"]
    said = straight_weeks(h, today, "GTC")
    # the pint the menu has, then the quart it has no more, by the name on its checks; the lunch size never
    # sold and is gone, so nothing tells of it
    assert sizes_said(said) == [{"variant": "GTC:pint", "name": "Pint"}, {"variant": "GTC:quart", "name": "Quart"}]
    assert [sold_as(size(week, "GTC:quart")) for week in said[:3]] == [
        (1, "24.95", "24.95"),
        (2, "49.90", "24.95"),
        (0, "0.00", None),
    ]
    # with the quart gone and never sold in these weeks, one size is left: none to tell apart
    del today.variants["GTC:pint"]
    today.variants["GTC:quart"] = load_definitions("restaurant").variants["GTC:quart"]
    only = straight_weeks(a_table(type_costs(hub(), CHICKEN), "q9", 9, (QUART, 2)), today, "GTC")
    assert sizes_said(only) == [] and all(its_row(week)["sizes"] == [] for week in only if week["dishes"])
    # a size the menu has no more that last sold in the seven days the oldest week is held beside is told of
    # all the same: it is in that week's figures of the week before
    old = a_table(type_costs(hub(), CHICKEN), "old", 16, (GTC, 1))
    first, _ = weeks_before(TUESDAY, WEEKS + 1)[-1]
    old.table("q0", noon(first, 18), table="4")
    old.ring("q0", "L0", QUART, noon(first, 18) + 60_000, qty=2)
    gone = load_definitions("restaurant")
    del gone.variants["GTC:quart"]
    del gone.variants["GTC:lunch"]
    told = straight_weeks(old, gone, "GTC")
    assert sizes_said(told) == [PINT_NAMED, QUART_NAMED]
    assert [sold_as(size(week, "GTC:quart")) for week in told] == [(0, "0.00", None)] * WEEKS
    assert size(told[-1], "GTC:quart")["before_count"] == 2 and its_row(told[-1])["before_count"] == 2


def test_a_size_gone_from_the_menu_reads_under_one_name_in_every_week():
    # the quart was called "Family" on the checks of the 9th and "Quart" on those of the 10th; then it left the menu
    h = chicken_weeks()
    today = load_definitions("restaurant")
    del today.variants["GTC:quart"]
    ninth = date(2026, 11, 9)
    sales = [
        replace(
            sale,
            lines=tuple(
                line._replace(size="Family") if line.variant == "GTC:quart" and sale.day == ninth else line
                for line in sale.lines
            ),
        )
        for sale in the_sales(h)
    ]
    assert {line.size for sale in sales for line in sale.lines if line.variant == "GTC:quart"} == {"Family", "Quart"}
    said = straight_weeks(h, today, "GTC", sales)
    # it is called what its newest checks call it, once in the answer and so in every week: also in the week
    # all its checks say "Family", and in a week none of it sold
    assert sizes_said(said) == [PINT_NAMED, LUNCH_NAMED, QUART_NAMED]  # (what the menu has first, in its order)
    assert all(size(week, "GTC:quart")["name"] == "Quart" for week in said)
    assert [sold_as(size(week, "GTC:quart")) for week in said[:2]] == [(1, "24.95", "24.95"), (2, "49.90", "24.95")]


def test_a_size_switched_off_is_told_of_only_where_it_sold_in_these_weeks():
    h = chicken_weeks()
    for off in ("GTC:quart", "GTC:lunch"):
        edit(h, "variant", off, active=False)
    got = of_dish(read_on(h, TUESDAY), "GTC")
    # the quart sold on the 9th and the 10th and keeps its weeks; the lunch size never sold, and nothing tells of it
    assert got["sizes"] == [PINT_NAMED, QUART_NAMED]
    assert [sold_as(size(week, "GTC:quart")) for week in got["weeks"][:2]] == [
        (1, "24.95", "24.95"),
        (2, "49.90", "24.95"),
    ]
    # switched off and never sold in these weeks, the two leave one size: none to tell apart, as of a dish of one
    pints = a_table(type_costs(hub(), CHICKEN), "p9", 9, (GTC, 2))
    for off in ("GTC:quart", "GTC:lunch"):
        edit(pints, "variant", off, active=False)
    alone = of_dish(read_on(pints, TUESDAY), "GTC")
    assert alone["sizes"] == [] and all(its_row(week)["sizes"] == [] for week in alone["weeks"])
    assert sold_as(its_row(alone["weeks"][1])) == (2, "27.90", "13.95")


def test_a_dish_switched_off_the_menu_keeps_the_weeks_it_sold_in_and_names_its_sizes_from_them():
    # four pints and a quart on the 2nd; then the dish is switched off the menu, and none of it sells
    h = a_table(type_costs(hub(), CHICKEN), "g2", 2, (GTC, 4), (QUART, 1))
    edit(h, "item", "GTC", active=False)
    got = of_dish(read_on(h, TUESDAY), "GTC")
    newest, before, third = got["weeks"][:3]
    # the newest week has no row for it, as its list has none: none sold in its days or in the seven before
    assert newest["dishes"] == [] and all(week["dishes"] == [] for week in got["weeks"][3:])
    assert not any(row["item"] == "GTC" for row in dishes(h, *days(newest))["dishes"])
    # the week it sold in has one, and so has the week that is held beside it
    assert sold_as(its_row(third)) == (5, "80.75", "16.15") and its_row(before)["before_count"] == 5
    # and the answer names the sizes all the same, from the first week that has a row
    assert got["sizes"] == [PINT_NAMED, QUART_NAMED, LUNCH_NAMED]
    assert sold_as(size(third, "GTC:quart")) == (1, "24.95", "24.95")
    assert (size(before, "GTC:quart")["count"], size(before, "GTC:quart")["before_count"]) == (0, 1)


def test_a_dish_with_a_number_of_its_own_is_held_to_it_in_every_week_and_so_is_each_size():
    # by the restaurant's 27 the pint at 13.95 (28.7%) and the quart (28.1%) are over; the chicken aims for 29
    # of its own, and nothing of it is over in any week. Each week's row of it says the number
    got = of_dish(read_on(aiming(chicken_weeks(), 27, {}, {"GTC": 29}), TUESDAY), "GTC")
    for week in got["weeks"]:
        row = its_row(week)
        assert row["aim_own"] == 29 and "over_aim" not in row
        assert not any("over_aim" in one or "aim_own" in one for one in row["sizes"])
        assert week["aim_percent"] == 27  # (the week still says what the restaurant aims for)
    # held to 28, the pint is over where it sold at 13.95 and the quart in both weeks, and each says the 28
    # it was held to: 4.00 is 28% of 14.29 (14.2857: up) and 7.00 of 25.00
    got = of_dish(read_on(aiming(chicken_weeks(), 27, {}, {"GTC": 28}), TUESDAY), "GTC")
    newest, before = got["weeks"][:2]
    assert "over_aim" not in size(newest, "GTC:pint")
    was = size(before, "GTC:pint")
    assert (was["over_aim"], was["aim_percent"], was["aim_each"]) == (True, 28, "14.29")
    for week in (newest, before):
        quart = size(week, "GTC:quart")
        assert (quart["over_aim"], quart["aim_percent"], quart["aim_each"]) == (True, 28, "25.00")
    # the dish as a whole: 27.2% in the newest week, within 28; 28.3% the week before, over it
    assert "over_aim" not in its_row(newest) and its_row(newest)["cost_percent"] == "27.2"
    assert (its_row(before)["cost_percent"], its_row(before)["over_aim"], its_row(before)["aim_percent"]) == (
        "28.3",
        True,
        28,
    )
    # and every other figure is what it is with no number of the dish's own
    plain = of_dish(read_on(aiming(chicken_weeks(), 27, {}), TUESDAY), "GTC")
    marks = ("aim_own", "over_aim", "aim_each", "sold_each", "aim_percent")

    def bare(row: dict) -> dict:
        return {
            key: [bare(one) for one in value] if key == "sizes" else value
            for key, value in row.items()
            if key not in marks
        }

    def figures(week: dict) -> dict:
        """A week without its dishes and without what its categories say of their dishes together."""
        own = [{key: value for key, value in row.items() if key not in OF_A_WHOLE} for row in week["categories"]]
        return {key: value for key, value in week.items() if key != "dishes"} | {"categories": own}

    for held, was_week in zip(got["weeks"], plain["weeks"], strict=True):
        assert [bare(row) for row in held["dishes"]] == [bare(row) for row in was_week["dishes"]]
        assert figures(held) == figures(was_week)
    # only what its category is held for is another: the chicken is the Chef's Specials' only dish with a
    # cost, so with a number of its own nothing is left to hold them for, in a week it sold in or stands beside
    for held, was_week in zip(got["weeks"][:3], plain["weeks"][:3], strict=True):
        assert its(was_week, "chefs")["whole"]["aim_percent"] == 27 and "apart" not in its(was_week, "chefs")
        chefs = its(held, "chefs")
        assert (chefs["apart"], chefs["rest"]["count"], "whole" in chefs) == (1, 0, False)
    assert not any(key in its(got["weeks"][3], "chefs") for key in OF_A_WHOLE)


def test_a_dish_that_aims_for_its_own_is_left_out_of_its_category_in_every_week():
    # the appetizers aim for 20; the spring roll is kept cheap on purpose and aims for 90
    h = read_on(aiming(four_weeks(), 30, {"sides": 20}, {"SPRINGROLL": 90}), TUESDAY)
    said = weeks(h)
    # each week is still the list's own reading of its days
    for week in said:
        assert week == as_the_list_reads(h, *days(week))
    newest, before, third, fourth = said[:4]
    # the newest week: the appetizers' own figures are every dish's, 42.25 of 151.20
    sides = its(newest, "sides")
    assert (sides["count"], sides["cost"], sides["costed_amount"], sides["cost_percent"]) == (
        24,
        "42.25",
        "151.20",
        "27.9",
    )
    # and they are held without the three spring rolls: 34.00 of 141.45, 24.0%, over 20 by 5.71 where with
    # them they were over by 12.01. The spring roll is not named
    assert (sides["apart"], sides["rest"]["count"], sides["rest"]["cost"], sides["rest"]["costed_amount"]) == (
        1,
        21,
        "34.00",
        "141.45",
    )
    assert sides["rest"]["cost_percent"] == "24.0"
    whole = sides["whole"]
    assert (whole["aim_percent"], whole["over_by"], whole["place"]) == (20, "5.71", 1)
    assert [(dish["name"], dish["over_by"]) for dish in whole["over_from"]] == [
        ("Chicken wings", "7.10"),
        ("Pu Pu Platter", "0.61"),
    ]
    # the week before: eight spring rolls put all the appetizers at 40.8%. Without them they are at 20.0%
    # (11.00 of 54.90), within their 20, and the bar stands first
    sides = its(before, "sides")
    assert (sides["cost_percent"], sides["apart"], sides["rest"]["cost_percent"]) == ("40.8", 1, "20.0")
    assert sides["whole"] == {"aim_percent": 20, "place": 2}
    assert its(before, "beer")["whole"]["place"] == 1
    # what a week says of the others in the days before it is what the week under it says of them
    for week, under in zip(said, said[1:], strict=False):
        if "rest" in its(week, "sides") and "rest" in its(under, "sides"):
            rest, was = its(week, "sides")["rest"], its(under, "sides")["rest"]
            assert (rest["before_count"], rest["before_amount"], rest["before_cost_percent"]) == (
                was["count"],
                was["amount"],
                was["cost_percent"],
            )
    # a week no spring roll sold in, nor the week under it: nothing was left out, and the week says so by
    # saying nothing
    assert not any(key in its(third, "sides") for key in ("apart", "rest"))
    assert its(third, "sides")["whole"]["over_by"] == "0.71"
    assert not any(key in its(fourth, "sides") for key in OF_A_WHOLE)
    # and no category that has no such dish says anything of it in any week
    assert not any(
        "apart" in row or "rest" in row for week in said for row in week["categories"] if row["code"] != "sides"
    )


def test_each_dish_has_its_own_weeks_and_a_number_changes_none_of_its_figures():
    h = read_on(four_weeks(), TUESDAY)
    plain = of_dish(h, "TSINGTAO")
    # four bottles on the 16th and two on the 10th, at 6.50 and 1.25
    row = its_row(plain["weeks"][0])
    assert (row["count"], row["amount"], row["cost"], row["cost_percent"]) == (6, "39.00", "7.50", "19.2")
    assert "over_aim" not in row and "aim_percent" not in plain["weeks"][0]
    # the egg roll is another dish with other weeks
    assert its_row(of_dish(h, "EGGROLL")["weeks"][0])["count"] == 10
    assert its_row(of_dish(h, "EGGROLL")["weeks"][1])["count"] == 6
    # with a number the same figures, and the mark where it is over it
    held = of_dish(aiming(h, 30, {"beer": 15}), "TSINGTAO")
    marked = its_row(held["weeks"][0])
    assert (marked["over_aim"], marked["aim_percent"]) == (True, 15)
    assert {key: marked[key] for key in row} == row


def test_a_code_the_menu_does_not_have_is_refused_and_no_dish_asked_is_the_answer_as_it_was():
    h = read_on(aiming(four_weeks(), 30, {}), TUESDAY)
    for code in ("NOSUCH", "wings", "sides", "WINGS:6pc"):
        got = h.c.get("/reports/dishes/weeks", params={"dish": code}, headers=h.manager())
        assert got.status_code == 422, (code, got.text)
        assert got.json()["detail"] == {"error": "unknown_dish", "message": "The menu has no such dish now."}
    assert h.c.get("/reports/dishes/weeks", params={"dish": ""}, headers=h.manager()).status_code == 422
    # asked for no dish, it says no dish and no dishes
    plain = answer(h)
    assert set(plain) == {"weeks", "now_ms"} and all("dishes" not in week for week in plain["weeks"])
    # and a dish's weeks are read with the same PIN as the rest
    assert h.c.get("/reports/dishes/weeks", params={"dish": "WINGS"}).status_code == 401
    assert h.c.get("/reports/dishes/weeks", params={"dish": "NOSUCH"}).status_code == 401


# --- who reads it ---------------------------------------------------------------------------------------------


def test_the_weeks_are_read_by_whoever_may_see_the_reports_and_by_nobody_else():
    h = read_on(aiming(four_weeks(), 30, {}), TUESDAY)
    assert h.c.get("/reports/dishes/weeks").status_code == 401
    assert h.c.get("/reports/dishes/weeks", headers={"Authorization": "Bearer nobody"}).status_code == 401
    # a host handed the reports reads what a manager reads, as in Dishes sold
    assert h.c.put("/settings/powers", json={"roles": {"reports": ["host"]}}, headers=h.manager()).status_code == 200
    host = session(h, "3333", "reports")
    assert answer(h, host) == answer(h)


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_the_weeks_read_the_same_from_postgres():
    import psycopg

    def drop() -> None:
        with psycopg.connect(DSN) as conn:
            conn.execute("DROP TABLE IF EXISTS ops, orders, schema_migrations")

    def rung(**more: object) -> Hub:
        h = night(type_costs(hub(**more), APPS | BAR), eggroll=10, spring=3, wings=6, pupu=1, draft=4, beer=4)
        night(h, "n9", day=9, spring=8, draft=6)
        night(h, "n2", day=2, draft=20, wings=1)
        return read_on(aiming(h, 30, {"sides": 20}), TUESDAY)

    drop()
    h = rung(postgres=DSN)
    try:
        assert weeks(h) == weeks(rung())
        assert [week["span"]["count"] for week in weeks(h)[:3]] == [28, 14, 21]
        assert of_dish(h, "WINGS")["weeks"] == of_dish(rung(), "WINGS")["weeks"]
        assert [its_row(week)["count"] for week in of_dish(h, "WINGS")["weeks"][:3]] == [6, 0, 1]
        # and each size of a dish by itself: four pints on the 16th, six on the 9th, twenty on the 2nd
        for key in ("weeks", "sizes"):
            assert of_dish(h, "DRAFT")[key] == of_dish(rung(), "DRAFT")[key]
        pints = [size(week, "DRAFT:pint") for week in of_dish(h, "DRAFT")["weeks"][:3]]
        assert [sold_as(row) for row in pints] == [(4, "28.00", "7.00"), (6, "42.00", "7.00"), (20, "140.00", "7.00")]
    finally:
        h.store.close()
    drop()
