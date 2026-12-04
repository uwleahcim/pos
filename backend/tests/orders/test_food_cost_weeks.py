"""The food cost week after week (docs/food-cost-aim.md, "Week after week").

`GET /reports/dishes/weeks` says the last eight spans of seven whole days before today, the newest first, each
as `GET /reports/dishes` reads those seven days beside the seven before them, without its list of dishes. So
a manager who changed a price or a portion sees in the weeks after it whether it worked. Nothing is reckoned
anew: a week is the list's own reading of its days, and these tests hold it to that. Asked for one dish
(`?dish=` and its code), each week also has that dish's own row of the list (docs/dishes-sold.md, "A dish
week after week"), and with it what one of the dish sold for in that week (`each`).
"""

from __future__ import annotations

from datetime import date, datetime, timedelta

import pytest

from pos import localtime
from pos.orders.dishes import WEEK_DAYS, WEEKS, weeks_before

from .test_cost_per_dish import catalog, hub, type_costs
from .test_day import DSN, Hub, at
from .test_dishes import dishes
from .test_food_cost_aim import BAR, aiming, bar_and_kitchen, session
from .test_push_or_fix import APPS, night

NOT_OF_A_WEEK = ("dishes", "max_days", "now_ms")
"""What `GET /reports/dishes` answers that a week does not carry: the dishes themselves, and what is said
once for the whole answer."""
COST_KEYS = ("cost", "costed_count", "costed_amount", "left", "cost_percent")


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


def as_listed(row: dict) -> dict:
    """A week's row of a dish without what only a week says of it: what one sold for."""
    return {key: value for key, value in row.items() if key != "each"}


def reprice(h: Hub, variant: str, price: str) -> Hub:
    """What the menu editor sends when a manager changes the price of a size."""
    read = catalog(h)
    rows = {v["key"]: {k: value for k, value in v.items() if k != "key"} for v in read["catalog"]["variant"]}
    change = {"kind": "variant", "op": "put", "data": rows[variant] | {"base_price": price}}
    saved = h.c.post(
        "/admin/menu/changes", json={"changes": [change], "revision": read["revision"]}, headers=h.manager()
    )
    assert saved.status_code == 200, saved.text
    return h


def test_one_dish_week_after_week_is_its_own_row_of_each_week_as_dishes_sold_writes_it():
    h = read_on(aiming(four_weeks(), 30, {"sides": 20}), TUESDAY)
    got = of_dish(h, "WINGS")
    # the answer says the dish back: a hub from before it would not, and the app tells by that
    assert set(got) == {"weeks", "dish", "now_ms"} and got["dish"] == "WINGS"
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
    finally:
        h.store.close()
    drop()
