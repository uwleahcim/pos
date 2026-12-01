"""Free dishes on the bill (docs/points.md, "Free dishes on the bill").

Where the owner turned it on, the bill of the guest who pays a check names the dishes of the owner's list
their points already get, the dearest first and three at most; or, where their points get none, the dish
that takes the fewest and how many more it takes. A switch of its own, off until somebody turns it on, and
nothing until a dish is listed. Words only, by the count the bill says: no trade is made by them, no figure
moves, and no alcoholic drink is named whatever points pay for."""

from __future__ import annotations

import re
from datetime import date
from decimal import Decimal

import pytest

from pos import localtime
from pos.orders.points import REWARDS_SHOWN, Points, reward_words
from pos.printing.escpos import Builder

from ..printing.fake_printer import decode
from .test_ask_number_on_bill import ASKS, asked
from .test_check_guests import check, type_number
from .test_day import DSN, EGGROLL, WINGS, Hub, at
from .test_guest_tags import book_table, seat
from .test_guests import GTC, LINDA, guests
from .test_points import a_year_of_points, close, has, put, rules, save
from .test_points_on_bill import WIDE, bill, bills, said_of_points, sample, with_parties
from .test_rewards import A_BEER, A_QUART, EGGS, ROLLS, offer, table, trade
from .test_spend_points import lindas, spend, spending
from .test_walk_in_number import WALKER

SOME_WINGS = {"item": "WINGS", "points": 99}
A_PLATTER = {"item": "PUPU", "points": 250}

HERS = [
    "Free with Linda's points:",
    "General Tso's Chicken (Quart), 90 points",
    "or Spring roll, 60 points",
]
"""What the bill of Linda, who has 99 points, says where spring rolls are 60 points and a quart 90."""


def named(lines: list[str]) -> list[str]:
    """The lines of a bill that speak of dishes to be had for points, as they read."""
    told = re.compile(r"^Free with |^Free .+ with [\d,]+ (more )?points?$|, [\d,]+ points?$")
    return [line.strip() for line in lines if told.search(line.strip())]


def naming(*dishes: dict, worth: str = "", **more) -> Hub:
    """The year's guests with their points (Linda has 99), on a hub where these dishes can be had for points
    (spring rolls for 60 and a quart of General Tso's for 90 unless said) and the bills name them."""
    h = spending(worth) if worth else a_year_of_points("1")
    save(h, rewards=list(dishes or (ROLLS, A_QUART)), rewards_on_bill=True, **more)
    return h


# --- off until somebody turns it on ------------------------------------------------------------------------------


def test_a_bill_names_no_dish_until_the_owner_turns_it_on():
    h = a_year_of_points("1")
    save(h, rewards=[ROLLS, A_QUART])
    lindas(h)
    assert rules(h)["rewards_on_bill"] is False
    assert named(bill(h)) == [] and said_of_points(bill(h)) == []
    # a manager's to turn on, and anybody's to read
    assert h.c.put("/settings/points", json={"rewards_on_bill": True}).status_code in (401, 403)
    assert save(h, rewards_on_bill=True)["rewards_on_bill"] is True and rules(h)["rewards_on_bill"] is True
    assert named(bill(h)) == HERS
    # and off again
    assert save(h, rewards_on_bill=False)["rewards_on_bill"] is False
    assert named(bill(h)) == []


def test_the_switch_is_one_of_its_own_and_moves_nothing_else():
    h = spending()
    save(h, rewards=[ROLLS, A_QUART])
    before = rules(h)
    after = save(h, rewards_on_bill=True)
    assert {**after, "rewards_on_bill": False} == before  # no version, no rate, no worth, no dish moved
    assert after["on_bill"] is False and after["ask_number"] is False  # the other words of the bill are theirs
    assert h.c.app.state.settings.get("points")["rewards_on_bill"] is True
    assert save(h, spend_pin=False)["rewards_on_bill"] is True  # left out: as it was
    assert save(h, on_bill=True, ask_number=True)["rewards_on_bill"] is True
    assert save(h, rewards_on_bill=False)["on_bill"] is True and rules(h)["ask_number"] is True
    assert save(h, rewards=[ROLLS])["rewards_on_bill"] is False
    assert has(h, LINDA) == 99
    # a setting that was never touched holds nothing of it, and one read with care takes only a plain yes
    assert "rewards_on_bill" not in Points.of({}).stored()
    assert Points.of({"rewards_on_bill": "yes"}).rewards_on_bill is False
    assert Points.of(Points.of({"rewards_on_bill": True}).stored()).rewards_on_bill is True
    assert put(h, rewards_on_bill="perhaps").status_code == 422
    with pytest.raises(ValueError, match="rewards_on_bill is true or false"):
        Points().saved({"rewards_on_bill": "yes"}, today=date(2026, 11, 16))


def test_turned_on_with_no_dish_listed_it_prints_nothing_until_one_is():
    h = a_year_of_points("1")
    assert save(h, rewards_on_bill=True)["rewards_on_bill"] is True  # nothing stops the switch
    lindas(h)
    assert named(bill(h)) == [] and named(sample(h)) == []
    save(h, rewards=[ROLLS])
    assert named(bill(h)) == ["Free with Linda's points:", "Spring roll, 60 points"]
    save(h, rewards=[])  # the list emptied: the switch stays, and says nothing
    assert rules(h)["rewards_on_bill"] is True and named(bill(h)) == []


# --- the words ---------------------------------------------------------------------------------------------------


@pytest.mark.parametrize(
    ("given", "words"),
    [
        ({}, ()),
        ({"has": 500}, ()),  # no dish to name
        ({"has": 99, "dishes": [("Spring roll", 60)]}, ("Free with your points:", "Spring roll, 60 points")),
        # the dearest first, and "or" before every one after it: points for two are promised one
        (
            {"name": "Linda", "has": 99, "dishes": [("Spring roll", 60), ("General Tso's Chicken (Quart)", 90)]},
            tuple(HERS),
        ),
        # exactly enough is enough, and a dish past the count is left out of the list
        (
            {"has": 90, "dishes": [("Egg roll", 91), ("Wings", 90), ("Tea", 1)]},
            ("Free with your points:", "Wings, 90 points", "or Tea, 1 point"),
        ),
        # three at most, and dishes that cost the same in the order the owner listed them
        (
            {"has": 1000, "dishes": [("A", 50), ("B", 300), ("C", 300), ("D", 200), ("E", 1000)]},
            ("Free with your points:", "E, 1,000 points", "or B, 300 points", "or C, 300 points"),
        ),
        # where their points get none: the dish that takes the fewest, and how many more
        ({"has": 99, "dishes": [("Pu pu platter", 250), ("Wings", 120)]}, ("Free Wings with 21 more points",)),
        ({"has": 59, "dishes": [("Spring roll", 60)]}, ("Free Spring roll with 1 more point",)),
        (
            {"name": "Linda", "has": 99, "dishes": [("Egg roll", 100), ("Spring roll", 100)]},
            ("Free Egg roll with 1 more point",),
        ),
        # a guest with none yet is told what the dish costs: there is nothing to add "more" to
        ({"dishes": [("Spring roll", 60)]}, ("Free Spring roll with 60 points",)),
        ({"has": -5, "dishes": [("Spring roll", 60)]}, ("Free Spring roll with 60 points",)),
        ({"has": 1, "dishes": [("Peking duck", 12_346)]}, ("Free Peking duck with 12,345 more points",)),
        # a dish with no name or no cost is none
        ({"has": 99, "dishes": [("  ", 10), ("Soup", 0), ("Tea", -3)]}, ()),
    ],
)
def test_what_the_bill_says_of_dishes(given, words):
    assert reward_words(**given) == words


def test_a_dish_is_named_whole_and_a_line_too_long_is_the_printers_to_wrap():
    long = "Crispy  whole   red snapper with ginger, scallion and black bean sauce"
    whole = "Crispy whole red snapper with ginger, scallion and black bean sauce"
    head, dish = reward_words(has=500, dishes=[(long, 400)])
    assert dish == f"{whole}, 400 points"
    assert reward_words(has=1, dishes=[(long, 400)]) == (f"Free {whole} with 399 more points",)
    assert REWARDS_SHOWN == 3
    assert len(head) <= 32  # the head fits the narrowest paper
    # on paper the line breaks between words, and both halves stand in the middle
    b = Builder(dots=576)
    b.line(dish, center=True)
    assert [line.strip() for line in decode(bytes(b)).text] == [
        "Crispy whole red snapper with ginger, scallion",
        "and black bean sauce, 400 points",
    ]


# --- on the guest's bill ----------------------------------------------------------------------------------------


def test_the_lines_stand_under_the_count_above_the_closing_lines_in_the_middle():
    h = naming(worth="10", on_bill=True)
    lindas(h)
    answer = h.c.post("/orders/w-1/bill")
    assert answer.status_code == 202, answer.text
    lines = [line.rstrip() for line in decode(h.c.app.state.printing.store.get(answer.json()["job_id"]).data).text]
    at_ = lines.index("Linda has 99 points")
    total = next(i for i, line in enumerate(lines) if line.startswith("TOTAL"))
    assert total < at_ < lines.index("Thank you!")
    assert lines[at_ - 1] == "-" * WIDE
    assert lines[at_ : at_ + 8] == [
        "Linda has 99 points",
        "worth $9.90 off a check",
        "This check earns 17 more points",
        *HERS,
        "-" * WIDE,
        "Thank you!",
    ]
    assert all(len(line) <= WIDE for line in lines)
    # in the middle of the paper, as words: never in the column of the money, which adds up
    paper = h.c.get("/print/log/paper", params={"job": answer.json()["job_id"]}, headers=h.manager()).json()
    steps = {step.get("text"): step for step in paper["pages"][0] if step.get("k") == "line"}
    for words in HERS:
        assert steps[words] == {"k": "line", "text": words, "center": True}
    money = h.check("w-1")
    assert "TOTAL" + f"${money['total']}".rjust(19) in lines


def test_the_dishes_print_with_or_without_the_count():
    h = naming()
    lindas(h)
    # the dishes alone: the count is another switch
    assert said_of_points(bill(h)) == HERS and named(bill(h)) == HERS
    save(h, on_bill=True)
    assert said_of_points(bill(h)) == ["Linda has 99 points", "This check earns 17 more points", *HERS]
    # the count alone, as it always printed
    save(h, rewards_on_bill=False)
    assert said_of_points(bill(h)) == ["Linda has 99 points", "This check earns 17 more points"]


def test_a_guest_who_is_short_is_told_how_many_more_the_nearest_dish_takes():
    h = naming(SOME_WINGS, A_PLATTER, on_bill=True)
    check(h, "w-1", "B4", GTC, EGGROLL)
    type_number(h, "w-1", WALKER, "Dana")  # nobody the hub has seen: no points yet
    assert said_of_points(bill(h)) == [
        "Dana earns 17 points on this check",
        "Free Chicken wings with 99 points",
    ]
    lindas(h, "w-2")
    # by the count the bill says: Linda's 99 get the wings, and the platter is not spoken of
    assert named(bill(h, "w-2")) == ["Free with Linda's points:", "Chicken wings, 99 points"]
    save(h, rewards=[{**SOME_WINGS, "points": 120}, A_PLATTER])
    assert said_of_points(bill(h, "w-2")) == [
        "Linda has 99 points",
        "This check earns 17 more points",
        "Free Chicken wings with 21 more points",
    ]


def test_points_traded_or_spent_on_the_check_leave_what_is_left_to_go_by():
    h = naming(worth="10", on_bill=True)
    table(h)
    assert named(bill(h)) == HERS
    trade(h, "w-1", "SPRINGROLL", "L3")  # sixty of her 99 for the spring rolls on this check
    lines = bill(h)
    assert said_of_points(lines)[-4:] == [
        "Linda has 39 points left",
        "worth $3.90 off a check",
        "This check earns 17 more points",
        "Free Spring roll with 21 more points",
    ]
    # points spent as money count the same way
    h2 = naming(worth="10", on_bill=True)
    lindas(h2)
    spend(h2, "w-1", 50)
    assert said_of_points(bill(h2))[-1] == "Free Spring roll with 11 more points"


def test_the_copy_of_a_paid_check_goes_by_the_count_that_holds_what_it_earned():
    h = naming(ROLLS, {**A_QUART, "points": 110}, on_bill=True)
    lindas(h)
    assert named(bill(h)) == ["Free with Linda's points:", "Spring roll, 60 points"]
    close(h, "w-1")
    assert has(h, LINDA) == 116
    assert said_of_points(bill(h)) == [
        "Linda has 116 points",
        "This check earned 17 points",
        "Free with Linda's points:",
        "General Tso's Chicken (Quart), 110 points",
        "or Spring roll, 60 points",
    ]


def test_three_dishes_at_most_the_dearest_first():
    h = naming(ROLLS, EGGS, A_QUART, SOME_WINGS, {"item": "SODA", "points": 20})
    lindas(h)
    assert named(bill(h)) == [
        "Free with Linda's points:",
        "Chicken wings, 99 points",
        "or General Tso's Chicken (Quart), 90 points",
        "or Spring roll, 60 points",
    ]


def test_a_dish_listed_for_any_size_is_named_alone_and_one_for_a_size_with_it():
    h = naming({"item": "GTC", "points": 80})
    lindas(h)
    assert named(bill(h)) == ["Free with Linda's points:", "General Tso's Chicken, 80 points"]
    save(h, rewards=[A_QUART])
    assert named(bill(h)) == ["Free with Linda's points:", "General Tso's Chicken (Quart), 90 points"]


# --- what a bill never names ------------------------------------------------------------------------------------


def test_no_alcoholic_drink_is_named_whatever_points_pay_for():
    h = naming(ROLLS, A_BEER, spend_alcohol=True)
    lindas(h)
    assert [r["id"] for r in rules(h)["rewards"]] == ["SPRINGROLL", "TSINGTAO"]  # the list holds the beer
    assert named(bill(h)) == ["Free with Linda's points:", "Spring roll, 60 points"]
    assert "Tsingtao" not in "".join(bill(h))
    # the beer alone: the bill has no dish to name, and it is not the nearest for a guest who is short either
    save(h, rewards=[A_BEER])
    assert named(bill(h)) == [] and named(sample(h)) == []
    save(h, rewards=[A_BEER, A_PLATTER])
    assert named(bill(h)) == ["Free Pu Pu Platter with 151 more points"]
    # at the table it can still be traded for: only the paper leaves it out
    h.ring("w-1", "L9", {"variant_id": "TSINGTAO:bottle", "entry_id": "dinner:B1"}, h.now + 5)
    assert "TSINGTAO" in [row["reward"] for row in offer(h)["lines"]]


def test_a_dish_that_left_the_menu_is_not_named():
    h = naming()
    kept = h.c.app.state.settings
    old = {"item": "MOOSHU", "variant": "", "points": 30, "name": "Last year's special", "size": ""}
    kept.put("points", {**kept.get("points"), "rewards": [old, *kept.get("points")["rewards"]]})
    assert [r["gone"] for r in rules(h)["rewards"]] == [True, False, False]
    lindas(h)
    assert named(bill(h)) == HERS
    kept.put("points", {**kept.get("points"), "rewards": [old]})
    assert named(bill(h)) == []


# --- which bills name dishes ------------------------------------------------------------------------------------


def test_a_bill_with_no_guest_names_no_dish_and_asks_as_it_did():
    h = naming(worth="10")
    check(h, "w-1", "B4", GTC, EGGROLL)
    assert said_of_points(bill(h)) == []  # no number, nobody seated: there are no points to go by
    save(h, ask_number=True)
    assert asked(bill(h)) == ASKS and named(bill(h)) == []


def test_a_party_the_host_seated_is_named_as_the_check_names_it():
    h = with_parties(naming())
    check(h, "t-1", "A7", GTC, EGGROLL)
    seat(h, book_table(h, "Linda P.", LINDA)["booking"], "t-1", table="A7")
    lines = bill(h, "t-1")
    assert named(lines) == ["Free with Linda P.'s points:", *HERS[1:]]
    assert LINDA not in "".join(lines)
    # a party that left no number has no points to weigh
    check(h, "t-2", "B5", GTC)
    seat(h, book_table(h, "Wu")["booking"], "t-2", table="B5")
    assert named(bill(h, "t-2")) == []


def test_a_bar_tab_and_a_number_with_no_name_are_spoken_to_as_you():
    h = naming()
    h.op("tab-1", "create", h.now - 60_000, order_type="dine_in", tab=True, customer_name="Blue jacket", phone=LINDA)
    h.ring("tab-1", "L1", GTC, h.now - 50_000)
    assert named(bill(h, "tab-1")) == ["Free with your points:", *HERS[1:]]
    check(h, "w-1", "B4", GTC)
    type_number(h, "w-1", LINDA)
    assert named(bill(h, "w-1")) == ["Free with your points:", *HERS[1:]]


def test_the_bills_of_a_table_on_several_checks_name_no_dish():
    h = naming(on_bill=True)
    lindas(h, "w-1", GTC, WINGS)
    h.op("w-1", "set_field", h.now + 1, split={"by": "even", "ways": 2})
    both = bills(h)
    assert len(both) == 2
    for lines in both:  # two people hold one each, and only one of them is Linda: no count, and no dish
        assert said_of_points(lines) == ["The checks at this table earn Linda 22 points"]
    save(h, on_bill=False)
    assert [said_of_points(lines) for lines in bills(h)] == [[], []]
    # put back on one check, the bill is the guest's again
    h.op("w-1", "set_field", h.now + 1, split=None)
    assert named(bill(h)) == HERS


def test_a_voided_order_and_a_hub_with_no_rate_name_no_dish():
    h = naming()
    lindas(h)
    h.op("w-1", "void_order", h.now + 1, reason="left")
    assert named(bill(h)) == []
    plain = Hub()  # nobody ever set a rate: there are no points, and the switch alone prints nothing
    save(plain, rewards=[ROLLS], rewards_on_bill=True)
    check(plain, "w-1", "B4", GTC)
    type_number(plain, "w-1", LINDA, "Linda")
    assert named(bill(plain)) == [] and named(sample(plain)) == []


# --- the sample, and a bill that prints whatever happens ---------------------------------------------------------


def test_the_sample_bill_names_what_240_points_get():
    h = naming(ROLLS, A_QUART, A_PLATTER, worth="10")
    # the bills name dishes and say no count: the sample is a guest's bill with the dishes alone
    assert said_of_points(sample(h)) == [
        "Free with your points:",
        "General Tso's Chicken (Quart), 90 points",
        "or Spring roll, 60 points",
    ]
    save(h, on_bill=True, ask_number=True)
    assert said_of_points(sample(h)) == [
        "You have 240 points",
        "worth $24.00 off a check",
        "This check earns 33 more points",
        "Free with your points:",
        "General Tso's Chicken (Quart), 90 points",
        "or Spring roll, 60 points",
    ]
    save(h, rewards=[A_PLATTER])
    assert said_of_points(sample(h))[-1] == "Free Pu Pu Platter with 10 more points"
    # no dish to name and no count: where the bills ask for a number the sample asks, as it did
    save(h, on_bill=False, rewards=[])
    assert asked(sample(h))[0] == "This check would earn you 33 points" and named(sample(h)) == []


def test_a_bill_prints_whether_or_not_the_dishes_can_be_read():
    h = naming()
    lindas(h)

    def broken(*_):
        raise RuntimeError("the menu is not answering")

    h.c.app.state.bill_points = broken
    lines = bill(h)
    assert named(lines) == [] and any(line.startswith("TOTAL") for line in lines)


def test_no_trade_is_made_and_no_figure_moves(monkeypatch):
    h = naming(worth="10")
    table(h)
    listed = guests(h)
    before = (h.check("w-1"), listed["guests"], listed["totals"], h.report(), offer(h))
    # A bill says the moment it was printed, to the second. The two that are held side by side below are
    # printed at one moment, so they differ in what the switch adds and never in a second that turned between.
    moment = localtime.now()
    monkeypatch.setattr(localtime, "now", lambda: moment)
    save(h, rewards_on_bill=False)
    quiet = bill(h)
    save(h, rewards_on_bill=True)
    lines = bill(h)
    assert named(lines) == HERS
    # the bill is the one it was, with three lines more
    assert [line for line in lines if line.strip() not in HERS and set(line) != {"-"}] == [
        line for line in quiet if set(line) != {"-"}
    ]
    listed = guests(h)
    assert (h.check("w-1"), listed["guests"], listed["totals"], h.report(), offer(h)) == before
    assert has(h, LINDA) == 99 and h.check("w-1")["discounts"] == []
    assert Decimal(h.check("w-1")["subtotal"]) == Decimal("20.70")


# --- in PostgreSQL -----------------------------------------------------------------------------------------------


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_the_bill_names_dishes_from_postgres_too():
    import psycopg

    with psycopg.connect(DSN, autocommit=True) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, schema_migrations")
    h = Hub(now=at(18, day=10), postgres=DSN)
    try:
        save(h, per_dollar="1", rewards=[ROLLS, {**A_QUART, "points": 10}], rewards_on_bill=True)
        lindas(h, "old-1")
        close(h, "old-1")  # 17 points
        h.now = at(21)
        lindas(h)
        assert h.c.app.state.settings.get("points")["rewards_on_bill"] is True
        assert named(bill(h)) == ["Free with Linda's points:", "General Tso's Chicken (Quart), 10 points"]
        save(h, rewards=[ROLLS])
        assert named(bill(h)) == ["Free Spring roll with 43 more points"]
    finally:
        h.store.close()
        with psycopg.connect(DSN, autocommit=True) as conn:
            conn.execute("DROP TABLE IF EXISTS ops, orders, schema_migrations")
